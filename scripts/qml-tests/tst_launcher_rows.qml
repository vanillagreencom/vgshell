import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Unit
import "../../shell/plugins/vgs.launcher"

// Launcher row reconciliation: typing keeps delegates for staying rows, updates
// changed data and height in place, reconciles duplicate itemIds cleanly, and
// drives ListEntrance for newly added rows and menu-change (navReset) rebuilds.
Item {
    id: root
    width: 900
    height: 700

    readonly property string pngA: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
    readonly property string pngB: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="

    QtObject {
        id: fakeShell
        property var launched: []
        readonly property var tui: ({ entries: [] })
        readonly property var shortcut: ({ menu: [], revision: "", rows: function () { return []; }, activate: function () { return "ok"; } })
        readonly property var run: ({ detached: function (argv) { fakeShell.launched.push(argv); return "ok"; } })
        readonly property var surfaces: ({ hide: function () { return "ok"; }, openPage: function () {} })
    }

    Launcher { id: launcher; anchors.fill: parent; shell: fakeShell }

    UnitCase {
        id: testCase
        name: "launcherRows"
        when: windowShown

        property var seenRows: []
        property int builtRows: 0
        property var trackedContentItem: null

        Connections {
            target: testCase.trackedContentItem
            function onChildrenChanged() { testCase.recordBuiltRows(); }
        }

        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children) found.push(child);
            return found;
        }

        function recordBuiltRows() {
            if (trackedContentItem === null) return;
            for (const child of trackedContentItem.children) {
                if (child.itemId === undefined || child.kind === undefined || child.plate === undefined) continue;
                if (seenRows.indexOf(child) === -1) { seenRows.push(child); builtRows += 1; }
            }
        }

        function resetBuildCounter() { recordBuiltRows(); builtRows = 0; }
        function settle() { verify(waitForPolish(root.Window.window)); verify(renderedFrame(launcher)); recordBuiltRows(); }
        function rowIconTile(row) { return descendants(row).find(i => i.iconName !== undefined && i.active !== undefined); }
        function rowImage(row) { return descendants(row).find(i => i instanceof Image); }
        function rowEntrance(row) { verify(row.transform.length > 0); return row.transform[0]; }

        function liveRowsById(list) {
            const map = {};
            for (let i = 0; i < list.count; i++) {
                const item = list.itemAtIndex(i);
                if (item !== null) map[item.itemId] = item;
            }
            return map;
        }

        function seedLauncher() {
            launcher.close();
            fakeShell.launched = [];
            const mk = (id, name, desc) => ({ id: id, name: name, genericName: desc, comment: "", keywords: [], icon: "" });
            const apps = [mk("alph-0", "Alphone", "Alphone item"), mk("alp-0", "Alpine", "Alpine item"), mk("al-0", "Alt Utility", "Alt item")];
            for (let i = 0; i < 4; i++) apps.push(mk("alpha-" + i, "Alpha " + i, "Alpha item " + i));
            for (let i = 0; i < 53; i++) apps.push(mk("nord-" + i, "Nord " + i, "Nord item " + i));
            DesktopEntries.applications.values = apps;
            launcher.readMenu("shipped", "stand-in", JSON.stringify({
                schemaVersion: 1,
                items: {
                    apps: { icon: "layout-grid", label: "Apps", description: "Installed items", provider: "apps" },
                    tools: { icon: "wrench", label: "Tools", description: "Utility items" },
                    "tools.alpha": { icon: "terminal", label: "Alpha Tool", description: "Run alpha tool", run: ["cmd-alpha"] },
                    "tools.bolt": { icon: "compass", label: "Bolt Tool", description: "Run bolt tool", run: ["cmd-bolt"] },
                    quick: { icon: "zap", label: "Quick Alpha", description: "Initial quick detail", run: ["cmd-quick"] }
                }
            }));
            launcher.userEntries = []; launcher.missing = [];
            launcher.shippedSettled = true; launcher.userSettled = true;
            launcher.open("{}");
            const all = descendants(launcher);
            const list = all.find(i => i.model !== undefined && typeof i.positionViewAtIndex === "function");
            const field = all.find(i => i.cursorRectangle !== undefined && i.selectionColor !== undefined);
            verify(list !== undefined && field !== undefined);
            trackedContentItem = list.contentItem; seenRows = []; builtRows = 0;
            tryCompare(field, "activeFocus", true);
            settle();
            return { list: list, model: list.model, field: field };
        }

        function init() { UnitTheme.reset(); compare(UnitTheme.override({ motion: { scale: 0 } }), "ok"); }
        function cleanup() {
            trackedContentItem = null; seenRows = []; builtRows = 0;
            launcher.close(); DesktopEntries.applications.values = []; UnitTheme.reset();
        }

        // 1. Staying rows keep their delegates across a 5-letter query.
        function test_five_letter_query_retains_staying_rows() {
            const p = seedLauncher();
            launcher.loadProvider("apps");
            settle();
            const letters = ["a", "l", "p", "h", "a"], builtPerLetter = [], replacedStaying = [];
            let stayingChecked = 0;
            for (let k = 0; k < letters.length; k++) {
                const before = liveRowsById(p.list);
                resetBuildCounter();
                keyClick(letters[k]);
                settle();
                builtPerLetter.push(builtRows);
                const after = liveRowsById(p.list);
                if (k === 0) compare(Object.keys(after).length, p.model.count, "all first-letter matches fit inside viewport");
                for (const id of Object.keys(after)) {
                    if (before[id] === undefined) continue;
                    stayingChecked += 1;
                    if (after[id] !== before[id]) replacedStaying.push(letters.slice(0, k + 1).join("") + ":" + id);
                }
            }
            console.info("launcher-rows: five-letter query=alpha built_per_letter=" + JSON.stringify(builtPerLetter)
                + " staying_checked=" + stayingChecked + " replaced_staying=" + replacedStaying.length);
            compare(launcher.filterText, "alpha");
            verify(p.model.count >= 6 && stayingChecked > 0);
            compare(replacedStaying.length, 0, "staying rows keep their delegates: " + replacedStaying.slice(0, 5).join(", "));
            for (let k = 1; k < builtPerLetter.length; k++)
                compare(builtPerLetter[k], 0, "letter " + (k + 1) + " built no new rows");
        }

        // 2. A kept row updates label, detail, icon/appIcon and height in place.
        function test_staying_row_updates_data_and_height() {
            const p = seedLauncher();
            const setOpts = opts => { resetBuildCounter(); launcher.options = opts; launcher.rebuildDisplay(); settle(); };
            launcher.openRequest({ mode: "select", prompt: "Pick", options: ["terminal\tAlpha", "compass\tBeta\tSecond"], selectionFile: "", doneFile: "", width: 420, maxHeight: 320 });
            launcher.request = null;
            settle();
            const opt0 = p.list.itemAtIndex(0), heightBefore = launcher.visibleRowsHeight;
            compare([opt0.itemId, opt0.height, rowIconTile(opt0).iconName], ["option.0", launcher.look.row.height, "terminal"]);

            setOpts(["star\tAlpha Renamed\tAdded detail", "compass\tBeta\tSecond"]);
            compare([builtRows, p.list.itemAtIndex(0), opt0.label, opt0.detail, rowIconTile(opt0).iconName, opt0.height],
                [0, opt0, "Alpha Renamed", "Added detail", "star", launcher.look.row.detailHeight]);
            verify(launcher.visibleRowsHeight > heightBefore);

            setOpts(["folder\tAlpha Renamed", "compass\tBeta\tSecond"]);
            compare([builtRows, p.list.itemAtIndex(0), opt0.detail, rowIconTile(opt0).iconName, opt0.height],
                [0, opt0, "", "folder", launcher.look.row.height]);

            launcher.open("{}"); launcher.setFilter("f: note");
            launcher.openWithTarget = { path: "/sandbox/note.txt", name: "note.txt" };
            launcher.openWithApps = [{ desktopFile: "ed.desktop", name: "Editor", icon: root.pngA, isDefault: true }];
            launcher.rebuildDisplay(); settle();
            const ow = p.list.itemAtIndex(0);
            compare(rowImage(ow).source.toString(), root.pngA);

            resetBuildCounter();
            launcher.openWithApps = [{ desktopFile: "ed.desktop", name: "Editor Pro", icon: root.pngB, isDefault: false }];
            launcher.rebuildDisplay(); settle();
            compare([builtRows, p.list.itemAtIndex(0), ow.label, ow.detail, rowImage(ow).source.toString()],
                [0, ow, "Editor Pro", "", root.pngB]);
            tryVerify(() => rowImage(ow).status === Image.Ready);
        }

        // 3. Two rows sharing an itemId update, reorder, shrink and grow cleanly.
        function test_duplicate_item_ids_reconcile_cleanly() {
            const p = seedLauncher();
            const setApps = apps => { resetBuildCounter(); launcher.openWithApps = apps; launcher.rebuildDisplay(); settle(); };
            const appRow = (df, name, icon, def) => ({ desktopFile: df, name: name, icon: icon, isDefault: def });
            launcher.setFilter("f: dup");
            launcher.openWithTarget = { path: "/sandbox/dup.txt", name: "dup.txt" };
            setApps([appRow("dup.desktop", "Dup First", root.pngA, true), appRow("dup.desktop", "Dup Second", root.pngB, false), appRow("other.desktop", "Other", "", false)]);
            compare(p.model.count, 5);
            const r0 = p.list.itemAtIndex(0), r1 = p.list.itemAtIndex(1), r2 = p.list.itemAtIndex(2);
            verify(r0 !== r1 && r0.itemId === "with:dup.desktop" && r1.itemId === "with:dup.desktop");

            setApps([appRow("dup.desktop", "Dup First v2", root.pngB, false), appRow("dup.desktop", "Dup Second v2", root.pngA, true), appRow("other.desktop", "Other", "", false)]);
            compare([builtRows, p.model.count, p.list.itemAtIndex(0), p.list.itemAtIndex(1)], [0, 5, r0, r1]);
            compare([r0.label, r0.detail, r0.appIcon, r1.label, r1.detail, r1.appIcon], ["Dup First v2", "", root.pngB, "Dup Second v2", "Default", root.pngA]);

            setApps([appRow("other.desktop", "Other", "", false), appRow("dup.desktop", "Dup First v2", root.pngB, false), appRow("dup.desktop", "Dup Second v2", root.pngA, true)]);
            compare([builtRows, p.list.itemAtIndex(0), p.list.itemAtIndex(1), p.list.itemAtIndex(2)], [0, r2, r0, r1]);

            setApps([appRow("other.desktop", "Other", "", false), appRow("dup.desktop", "Only Dup", root.pngA, true)]);
            compare([builtRows, p.model.count, p.list.itemAtIndex(1), r0.label], [0, 4, r0, "Only Dup"]);

            setApps([appRow("other.desktop", "Other", "", false), appRow("dup.desktop", "Only Dup", root.pngA, true), appRow("dup.desktop", "Second Added", root.pngB, false)]);
            const rAdded = p.list.itemAtIndex(2);
            compare([builtRows, p.model.count, p.list.itemAtIndex(1), rAdded.label], [1, 5, r0, "Second Added"]);
            verify(rAdded !== r0);
        }

        // 4. New rows enter via ListEntrance while staying rows stay still;
        //    menu navigation (navReset) rebuilds every row fresh with direction.
        function test_nav_reset_and_row_entrance() {
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            const p = seedLauncher();
            launcher.loadProvider("apps"); settle();
            launcher.setFilter("alph"); settle();
            for (let i = 0; i < p.list.count; i++) {
                const row = p.list.itemAtIndex(i);
                if (row !== null) tryCompare(rowEntrance(row).run, "running", false, 1500);
            }

            const beforeNarrow = liveRowsById(p.list);
            launcher.setFilter("alpha");
            verify(waitForPolish(root.Window.window));
            for (let i = 0; i < Math.min(6, p.list.count); i++) {
                const row = p.list.itemAtIndex(i);
                compare(row, beforeNarrow[row.itemId]);
                verify(!launcher.freshIds[row.itemId] && rowEntrance(row).progress === 1 && !rowEntrance(row).run.running);
            }

            const beforeWiden = liveRowsById(p.list);
            launcher.setFilter("al");
            verify(waitForPolish(root.Window.window));
            let enteringRow = null;
            for (let i = 0; i < p.list.count; i++) {
                const row = p.list.itemAtIndex(i);
                if (row === null) continue;
                if (beforeWiden[row.itemId] !== undefined) compare(rowEntrance(row).run.running, false);
                else {
                    verify(launcher.freshIds[row.itemId] === true && rowEntrance(row).direction === 0 && (rowEntrance(row).run.running || rowEntrance(row).progress < 1));
                    if (row.label === "Alphone") enteringRow = row;
                }
            }
            verify(enteringRow !== null, "newly added row started ListEntrance");
            verify(rowEntrance(enteringRow).progress < 1, "new row entrance still running before narrow");
            launcher.setFilter("alph");
            verify(waitForPolish(root.Window.window));
            compare(liveRowsById(p.list)[enteringRow.itemId], enteringRow, "kept row retains delegate while entering");
            tryCompare(rowEntrance(enteringRow), "progress", 1, 1500);
            tryCompare(rowEntrance(enteringRow).run, "running", false, 1500);

            launcher.setActiveMenu("tools", true);
            verify(waitForPolish(root.Window.window));
            compare(p.model.count, 2);
            for (let i = 0; i < p.list.count; i++) {
                const row = p.list.itemAtIndex(i);
                verify(launcher.freshIds[row.itemId] === true && rowEntrance(row).direction === 1 && (rowEntrance(row).run.running || rowEntrance(row).progress < 1));
            }

            launcher.showCategories = true;
            verify(launcher.goBack());
            verify(waitForPolish(root.Window.window));
            for (let i = 0; i < Math.min(3, p.list.count); i++) {
                const row = p.list.itemAtIndex(i);
                verify(launcher.freshIds[row.itemId] === true && rowEntrance(row).direction === -1);
            }

            launcher.setFilter("f: doc"); launcher.showOpenWith("/sandbox/doc.txt", "doc.txt"); settle();
            const revealBefore = liveRowsById(p.list)["with:reveal"];
            launcher.openWithApps = [{ desktopFile: "a.desktop", name: "App A", icon: "", isDefault: true }];
            launcher.navReset = true; launcher.navDirection = 1;
            launcher.rebuildDisplay();
            verify(waitForPolish(root.Window.window));
            const revealAfter = liveRowsById(p.list)["with:reveal"];
            verify(revealAfter !== revealBefore && launcher.freshIds["with:reveal"] === true && rowEntrance(revealAfter).direction === 1);
        }

        // 5. Rebuilding while a row is hovered clears hover if that row moved
        //    off the resting pointer, keeps hover disarmed at the resting point,
        //    and snaps the plate onto the replacement row at selectedIndex.
        function test_hover_rebuild_snaps_plate_to_selected_replacement() {
            const p = seedLauncher();
            launcher.setActiveMenu("tools", false);
            settle();
            compare(p.model.count, 2);
            const row0 = p.list.itemAtIndex(0);
            const boltRow = p.list.itemAtIndex(1);
            const plate = row0.plate;
            compare(boltRow.itemId, "tools.bolt");

            mouseMove(row0, row0.width / 2, row0.height / 2);
            mouseMove(boltRow, boltRow.width / 2, boltRow.height / 2);
            settle();
            compare([plate.hovered, plate.placed, plate.armed, launcher.selectedIndex], [boltRow, boltRow, true, 1]);
            const restScene = boltRow.mapToItem(null, boltRow.width / 2, boltRow.height / 2);

            launcher.readMenu("shipped", "stand-in", JSON.stringify({
                schemaVersion: 1,
                items: {
                    tools: { icon: "wrench", label: "Tools", description: "Utility items" },
                    "tools.alpha": { icon: "terminal", label: "Alpha Tool", run: ["cmd-alpha"] },
                    "tools.delta": { icon: "star", label: "Delta Tool", run: ["cmd-delta"] },
                    "tools.bolt": { icon: "compass", label: "Bolt Tool", run: ["cmd-bolt"] }
                }
            }));
            settle();
            const replacement = p.list.itemAtIndex(1);
            compare([p.model.count, launcher.selectedIndex, replacement.itemId, p.list.itemAtIndex(2)],
                [3, 1, "tools.delta", boltRow]);
            compare(plate.hovered, null, "hover cleared when hovered row moved off resting pointer");
            compare(plate.placed, replacement, "plate sits on replacement row at selectedIndex");
            compare(plate.y, replacement.y, "plate snapped to replacement row");

            const atRest = replacement.mapFromItem(null, restScene.x, restScene.y);
            mouseMove(replacement, atRest.x, atRest.y);
            settle();
            compare([plate.armed, plate.hovered, plate.placed], [false, null, replacement]);

            fakeShell.launched = [];
            keyClick(Qt.Key_Return);
            compare(fakeShell.launched.length, 1);
            compare(fakeShell.launched[0], ["cmd-delta"]);
        }

        // 6. Pressing a user-menu action, reloading the menu with a different
        //    command under the same itemId at the same position, and releasing
        //    does not run the replacement command.
        function test_press_release_across_rebuild_does_not_activate() {
            const p = seedLauncher();
            const loadUser = (label, cmd) => {
                launcher.readMenu("user", "user.json", JSON.stringify({
                    schemaVersion: 1,
                    items: { "tools.custom": { icon: "zap", label: label, run: [cmd] } }
                }));
                settle();
            };
            loadUser("Custom Old", "cmd-old");
            launcher.setActiveMenu("tools", false);
            settle();
            const idx = p.model.count - 1;
            const row = p.list.itemAtIndex(idx);
            compare(row.itemId, "tools.custom");

            fakeShell.launched = [];
            mousePress(row, row.width / 2, row.height / 2, Qt.LeftButton);
            loadUser("Custom Replaced", "cmd-new");
            compare([p.list.itemAtIndex(idx), row.label], [row, "Custom Replaced"]);
            mouseRelease(row, row.width / 2, row.height / 2, Qt.LeftButton);
            compare(fakeShell.launched.length, 0, "release across rebuild must not run replacement command");
            verify(launcher.opened);

            mouseClick(row, row.width / 2, row.height / 2, Qt.LeftButton);
            compare(fakeShell.launched.length, 1, "normal click without rebuild runs command");
            compare(fakeShell.launched[0], ["cmd-new"]);
        }
    }
}
