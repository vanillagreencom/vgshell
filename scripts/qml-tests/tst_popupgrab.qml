import QtQuick
import QtTest
import Quickshell
import qs.Ui
import qs.Unit

// The bars' shared grab (PopupGrab) and the part DismissScope takes in it.
// The stand-in HyprlandFocusGrab records the windows of each commit; what
// Hyprland does with them is the nested sandbox's to prove. The members are
// objects with the few parts of a PopupWindow the grab reads.
Item {
    id: root
    width: 200
    height: 100

    component Bar: QtObject {
        property string name
        property bool backingWindowVisible: true
        property bool pointerPast: false
        property var screen: ({ width: 800, height: 600 })
    }
    Bar { id: first; name: "first" }
    Bar { id: second; name: "second" }
    Bar { id: app; name: "app" }

    // Shows in Quickshell's order: `visible` is told first, while
    // backingWindowVisible already reads true and no surface exists. The
    // surface follows, and then backingWindowVisible's own signal
    // (PopupGrab.qml names the sources). Nothing reads that property of a
    // hidden popup, so it is true throughout.
    component Popup: QtObject {
        property string name
        property var pluginId
        property bool visible: false
        property bool surface: false
        readonly property bool backingWindowVisible: true
        property bool sharesGrab: true
        property var anchor: ({ item: owner })
        property bool closing: false
        property int asked: 0
        property var requestDismiss
        function reachSurface() {
            surface = true;
            backingWindowVisibleChanged();
        }
        function show() {
            visible = true;
            reachSurface();
        }
        onVisibleChanged: if (!visible) surface = false
    }
    Component { id: popupComponent; Popup {} }
    Item {
        id: owner
        width: 40
        height: 20
    }
    Popup { id: list; name: "list" }

    // The shipped popups a bar opens. Each is one more anchor in the bar.
    Item {
        id: shipped
        width: 40
        height: 20
        Menu { id: barMenu; MenuItem { text: "Open" } }
        Popover { id: barPopover; width: 80; Item { width: 60; height: 20 } }
    }
    Select { id: barSelect; width: 60; model: ["One", "Two"] }

    TestCase {
        name: "PopupGrab"
        when: windowShown

        property var commits: []
        function names() { return PopupGrab.grab.commits.slice(commits.length).map(windows => windows.map(window => window.name || "popup").join(",")); }
        // The commits since the last call.
        function taken() {
            const out = names();
            commits = PopupGrab.grab.commits;
            return out;
        }

        // An item at `x` of `window`, 10 wide.
        function item(window, x) {
            return { QsWindow: { window: window }, contains: p => p.x >= x && p.x < x + 10, mapFromItem: (from, px, py) => ({ x: px, y: py }) };
        }
        function popup(name, window, x) {
            const made = menu(name, window, x);
            made.pluginId = name;
            made.requestDismiss = () => { made.asked += 1; made.closing = true; };
            return made;
        }
        // A menu closes by its `visible` alone.
        function menu(name, window, x) {
            const made = popupComponent.createObject(root, { name: name, anchor: { item: item(window, x) } });
            PopupGrab.enroll(made);
            return made;
        }

        function init() {
            first.backingWindowVisible = true;
            second.backingWindowVisible = true;
            first.pointerPast = false;
            PopupGrab.addBar(first);
            PopupGrab.addBar(second);
            commits = [];
        }
        function cleanup() {
            for (const record of PopupGrab.enrolled.slice()) PopupGrab.forget(record.target);
            if (PopupGrab.pressedBar !== null) PopupGrab.barReleased(PopupGrab.pressedBar);
            compare(PopupGrab.grab, null, "no grab outlives its popups");
            PopupGrab.removeBar(first);
            PopupGrab.removeBar(second);
            QsWindow.window = null;
            list.visible = false;
        }

        function test_only_a_popup_of_a_bar_or_of_a_sharing_popup_shares() {
            const panel = popup("panel", first, 0);
            verify(PopupGrab.shares(panel.anchor.item));
            verify(PopupGrab.shares(item(panel, 0)));
            verify(!PopupGrab.shares(item(app, 0)));
            verify(!PopupGrab.shares(item(null, 0)));
            verify(!PopupGrab.shares(null));
        }

        // The bars alone in the grab would give a bar the keyboard. A panel
        // enrolls itself, and a DismissScope enrolls the popup it is in.
        function test_the_first_commit_is_the_popup_alone_data() {
            return [{ tag: "a panel", scoped: false }, { tag: "a popup of DismissScope", scoped: true }];
        }
        function test_the_first_commit_is_the_popup_alone(data) {
            QsWindow.window = first;
            const made = data.scoped ? list : popup("list", first, 0);
            list.sharesGrab = true;
            const host = createTemporaryQmlObject("import QtQuick\nLoader {}", root);
            if (data.scoped) host.setSource(UnitPaths.UI_DIR + "/overlay/DismissScope.qml", { popup: list, anchor: owner });
            made.visible = true;
            compare(PopupGrab.grab, null, "no grab before the popup's surface");
            made.reachSurface();
            compare(taken(), ["list", "list,first,second"]);
            made.visible = false;
            compare(PopupGrab.grab, null);
            made.show();
            commits = [];
            compare(taken(), ["list", "list,first,second"], "a second show");
        }

        // SummonPopup as shipped, but for the plugin slot, which needs the
        // shell's registry, the input mask, whose stand-in takes no box,
        // and the visibility its creation binds: the stand-in window would
        // show before the popup completes, and Quickshell's shows on a later
        // turn.
        function summonPopup() {
            const request = new XMLHttpRequest();
            const url = Qt.resolvedUrl("../../shell/Hosts/SummonPopup.qml");
            request.open("GET", url, false);
            request.send();
            let source = request.responseText;
            const swap = (from, to) => {
                compare(source.split(from).length, 2, from);
                source = source.replace(from, to);
            };
            swap("required property string pluginId", "property string pluginId: \"\"");
            swap("required property string kind", "property string kind: \"panel\"");
            swap("required property var request", "property var request: ({ anchor: shipped })");
            swap("visible: readyToMap && anchorItem !== null", "visible: false");
            swap("settingsPage: Registry.settingsPageOf(popup.kind, popup.pluginId)", "settingsPage: \"\"");
            swap("mask: Region { x: sized.x; y: sized.y; width: Math.ceil(sized.width); height: Math.ceil(sized.height) }", "");
            swap("            PluginSlot {", `            component Slot: FocusScope {
                property bool listed; property string kind; property string pluginId; property string hostKey
                property string settingsPage; property var screen; property bool closeOnUnload
                property bool closeCalled; property var instance: null
                signal built(var instance); signal buildFailed(string key)
                function focusInitial() {}
                function closeInstance() {}
                function resetCloseState() {}
            }
            Slot {`);
            const made = Qt.createQmlObject(source, root, url);
            verify(!made.readyToMap, "the first motion waits for the next turn");
            compare(PopupGrab.grab, null, "the anchor alone takes no grab");
            // The hidden stand-in has no frame driver. Deliver the
            // opening value the bar would give the card before mapping.
            made.motionProgress = 0.5;
            verify(made.readyToMap, "the first positive value permits mapping");
            return made;
        }

        function test_every_shipped_popup_of_a_bar_is_first_committed_alone_data() {
            return [{ tag: "a summoned panel" }, { tag: "a menu" }, { tag: "a popover" }, { tag: "a select's list" }];
        }
        function test_every_shipped_popup_of_a_bar_is_first_committed_alone(data) {
            QsWindow.window = first;
            const panel = data.tag === "a summoned panel" ? summonPopup() : null;
            const open = () => {
                if (panel !== null) panel.visible = true;
                else if (data.tag === "a menu") barMenu.open("pointer");
                else if (data.tag === "a popover") barPopover.open();
                else barSelect.clicked();
            };
            const close = () => {
                if (panel !== null) panel.visible = false;
                else if (data.tag === "a menu") barMenu.close();
                else if (data.tag === "a popover") barPopover.close();
                else barSelect.clicked();
            };
            for (const time of ["first", "second"]) {
                commits = [];
                open();
                verify(PopupGrab.grab !== null, time + " open");
                compare(taken(), ["popup", "popup,first,second"], time + " open");
                close();
                compare(PopupGrab.grab, null, time + " close");
            }
            if (panel !== null) panel.destroy();
        }

        function test_a_join_asked_too_early_waits_for_the_surface() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            panel.visible = true;
            PopupGrab.join(panel);
            compare(PopupGrab.grab, null);
            panel.reachSurface();
            taken();
            child.visible = true;
            PopupGrab.join(child);
            compare(taken(), [], "the open panel keeps the grab");
            child.reachSurface();
            compare(taken(), ["child", "child,panel,first,second"]);
        }

        function test_a_replaced_panel_that_opens_again_takes_the_grab_back() {
            const panel = popup("panel", first, 0), next = popup("next", first, 50);
            panel.show();
            next.show();
            taken();
            PopupGrab.join(panel);
            compare(taken(), ["panel", "panel,first,second"]);
            compare(next.asked, 1);
        }

        // The keyboard goes to the top because it is committed alone.
        function test_a_new_top_is_committed_alone_before_the_rest() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            panel.show();
            compare(taken(), ["panel", "panel,first,second"]);
            child.show();
            compare(taken(), ["child", "child,panel,first,second"]);
            compare(panel.asked, 0, "a child leaves its panel open");
            child.visible = false;
            compare(taken(), ["panel", "panel,first,second"]);
            second.backingWindowVisible = false;
            compare(taken(), ["panel,first"], "a bar that goes takes nothing else out");
            panel.visible = false;
            compare(PopupGrab.grab, null);
        }

        function test_a_second_panel_replaces_the_open_chain() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0), next = popup("next", second, 50);
            panel.show();
            child.show();
            taken();
            next.show();
            compare(taken(), ["next", "next,first,second"]);
            compare(panel.asked, 1);
            compare(child.visible, false);
            panel.visible = false;
            compare(taken(), [], "the replaced panel's late unmap commits nothing");
        }

        function test_a_press_beside_the_anchor_closes_the_chain_and_holds_the_bars_until_the_release() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            panel.show();
            child.show();
            taken();
            PopupGrab.barPressed(first, Qt.point(50, 5), "next");
            compare(child.visible, false);
            compare(panel.asked, 1);
            panel.visible = false;
            compare(taken(), ["panel,first,second", "first,second"], "no commit leaves the pressed bar out");
            PopupGrab.barReleased(first);
            compare(PopupGrab.grab, null);
        }

        function test_the_same_plugin_on_the_other_bar_goes_before_its_click() {
            const panel = popup("panel", first, 0);
            panel.show();
            PopupGrab.barPressed(second, Qt.point(5, 5), "panel");
            compare(panel.visible, false);
            compare(panel.asked, 0);
        }

        // The click runs between the press and the release, or after the
        // release in the same turn; either way it sees the root still open.
        function test_the_own_icon_closes_a_root_its_click_leaves_open_data() {
            return [
                { tag: "a toggle", root: "panel", click: panel => panel.requestDismiss(), asked: 1 },
                { tag: "a click that opens it again", root: "menu", click: () => {}, open: false },
                { tag: "a click that opens another surface", root: "menu", click: () => popup("other", first, 0).show(), open: false, top: "other" },
                { tag: "a click that reopens a closing panel", root: "panel", closing: true, click: panel => { panel.closing = false; }, asked: 0, open: true }
            ];
        }
        function test_the_own_icon_closes_a_root_its_click_leaves_open(data) {
            const made = data.root === "panel" ? popup("own", first, 0) : menu("own", first, 0);
            const child = menu("child", made, 0);
            made.show();
            child.show();
            made.closing = data.closing === true;
            PopupGrab.barPressed(first, Qt.point(5, 5), "own");
            compare(child.visible, false, "the list over the root closes with the press");
            compare(made.visible, true);
            compare(made.asked, 0, "the root is left to the click");
            PopupGrab.barReleased(first);
            data.click(made);
            wait(0);
            if (data.asked !== undefined) verify(data.asked === 0 ? made.asked === 0 : made.asked >= 1);
            if (data.open !== undefined) compare(made.visible, data.open);
            if (data.top !== undefined) compare(PopupGrab.members.map(member => member.name), [data.top]);
        }

        // Hyprland can give the bar the keyboard there, so the top is
        // committed alone again. A held press must not see that commit.
        function test_a_pointer_past_the_bar_gives_the_top_its_keys_back_data() {
            return [
                { tag: "a panel", commits: ["panel", "panel,first,second"] },
                { tag: "a list over a panel", child: true, commits: ["child", "child,panel,first,second"] },
                { tag: "a held press", held: true, commits: [], released: ["panel", "panel,first,second"] },
                { tag: "a held press back on the bar", held: true, back: true, commits: [], released: [] },
                { tag: "a held press that closed the chain", held: true, closed: true, commits: ["first,second"] },
                { tag: "no chain", none: true }
            ];
        }
        function test_a_pointer_past_the_bar_gives_the_top_its_keys_back(data) {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            if (!data.none) panel.show();
            if (data.child) child.show();
            if (!data.none) taken();
            if (data.held) PopupGrab.barPressed(first, Qt.point(5, 5), "panel");
            if (data.closed) panel.visible = false;
            first.pointerPast = true;
            PopupGrab.barPassed();
            if (data.commits !== undefined) compare(taken(), data.commits);
            if (data.back) first.pointerPast = false;
            if (data.held) PopupGrab.barReleased(first);
            if (data.released !== undefined) compare(taken(), data.released, "the release");
            if (data.none || data.closed) compare(PopupGrab.grab, null, "no grab without a popup");
        }

        // A lock ends the grab during a press, and its release never comes.
        function test_an_ended_grab_closes_the_chain_and_forgets_the_press() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            panel.show();
            child.show();
            PopupGrab.barPressed(first, Qt.point(5, 5), "panel");
            PopupGrab.grab.cleared();
            compare(panel.visible, false);
            compare(panel.asked, 0, "the chain unmaps at once");
            compare(PopupGrab.grab, null);
            compare(PopupGrab.pressedBar, null);
            const next = popup("next", first, 0);
            next.show();
            next.visible = false;
            compare(PopupGrab.grab, null, "a later chain leaves no grab");
        }

        function test_a_hold_with_no_release_ends_data() {
            return [{ tag: "the bar goes" }, { tag: "the mouse goes" }];
        }
        function test_a_hold_with_no_release_ends(data) {
            const panel = popup("panel", first, 0);
            panel.show();
            PopupGrab.barPressed(second, Qt.point(50, 5), "next");
            panel.visible = false;
            verify(PopupGrab.grab !== null, "the bars stay for the release");
            if (data.tag === "the bar goes") second.backingWindowVisible = false;
            else tryCompare(PopupGrab, "grab", null, 2 * Application.styleHints.mousePressAndHoldInterval);
            compare(PopupGrab.grab, null);
            compare(PopupGrab.pressedBar, null);
        }

        // DismissScope joins and leaves for the popup it is the root of, and
        // lays its catcher over any window but a bar.
        function test_a_dismiss_scope_joins_for_its_popup_data() {
            return [
                { tag: "in a bar", window: first, shares: true, native: false },
                { tag: "in an app window", window: app, shares: false, native: true }
            ];
        }
        function test_a_dismiss_scope_joins_for_its_popup(data) {
            QsWindow.window = data.window;
            list.sharesGrab = data.shares;
            const host = createTemporaryQmlObject("import QtQuick\nLoader { property var scope: item }", root);
            host.setSource(UnitPaths.UI_DIR + "/overlay/DismissScope.qml", { popup: list, anchor: owner });
            verify(host.scope !== null);
            list.show();
            compare(PopupGrab.members.length, data.shares ? 1 : 0);
            compare(host.scope.catcher !== null, data.native, "the catcher");
            list.visible = false;
            compare(PopupGrab.members.length, 0);
            list.show();
            host.destroy();
            tryVerify(() => PopupGrab.members.length === 0, 1000, "a popup destroyed while open leaves");
        }
    }
}
