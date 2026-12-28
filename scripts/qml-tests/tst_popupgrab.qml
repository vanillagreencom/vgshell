import QtQuick
import QtTest
import Quickshell
import qs.Ui
import qs.Unit

// The bars' shared grab (PopupGrab) and the part DismissScope takes in it.
// The stand-in HyprlandFocusGrab records the windows of each commit; what
// Hyprland does with them is the nested sandbox's to prove. The members are
// records with the few parts of a PopupWindow the grab reads.
Item {
    id: root
    width: 200
    height: 100

    component Bar: QtObject {
        property string name
        property bool backingWindowVisible: true
    }
    Bar { id: first; name: "first" }
    Bar { id: second; name: "second" }
    Bar { id: app; name: "app" }

    component Popup: QtObject {
        property string name
        property bool visible: false
        property bool backingWindowVisible: visible
        property bool sharesGrab: true
        property var anchor: ({ item: owner })
    }
    Item {
        id: owner
        width: 40
        height: 20
    }
    Popup { id: list; name: "list" }

    TestCase {
        name: "PopupGrab"
        when: windowShown

        property var commits: []
        function names() { return PopupGrab.grab.commits.slice(commits.length).map(windows => windows.map(window => window.name).join(",")); }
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
            const made = { name: name, pluginId: name, sharesGrab: true, anchor: { item: item(window, x) }, closing: false, shown: true, asked: 0 };
            Object.defineProperty(made, "visible", { get: () => made.shown, set: on => { made.shown = on; if (!on) PopupGrab.leave(made); } });
            made.requestDismiss = () => { made.asked += 1; made.closing = true; };
            return made;
        }
        // A menu closes by its `visible` alone.
        function menu(name, window, x) {
            const made = popup(name, window, x);
            made.requestDismiss = undefined;
            made.pluginId = undefined;
            return made;
        }

        function init() {
            first.backingWindowVisible = true;
            second.backingWindowVisible = true;
            PopupGrab.addBar(first);
            PopupGrab.addBar(second);
            commits = [];
        }
        function cleanup() {
            for (const member of PopupGrab.members.slice()) PopupGrab.leave(member);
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

        // The keyboard goes to the top because it is committed alone.
        function test_a_new_top_is_committed_alone_before_the_rest() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            PopupGrab.join(panel);
            compare(taken(), ["panel", "panel,first,second"]);
            PopupGrab.join(child);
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
            PopupGrab.join(panel);
            PopupGrab.join(child);
            taken();
            PopupGrab.join(next);
            compare(taken(), ["next", "next,first,second"]);
            compare(panel.asked, 1);
            compare(child.visible, false);
            panel.visible = false;
            compare(taken(), [], "the replaced panel's late unmap commits nothing");
        }

        function test_a_press_beside_the_anchor_closes_the_chain_and_holds_the_bars_until_the_release() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            PopupGrab.join(panel);
            PopupGrab.join(child);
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
            PopupGrab.join(panel);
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
                { tag: "a click that opens another surface", root: "menu", click: () => PopupGrab.join(popup("other", first, 0)), open: false, top: "other" },
                { tag: "a click that reopens a closing panel", root: "panel", closing: true, click: panel => { panel.closing = false; }, asked: 0, open: true }
            ];
        }
        function test_the_own_icon_closes_a_root_its_click_leaves_open(data) {
            const made = data.root === "panel" ? popup("own", first, 0) : menu("own", first, 0);
            const child = menu("child", made, 0);
            PopupGrab.join(made);
            PopupGrab.join(child);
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

        // A lock ends the grab during a press, and its release never comes.
        function test_an_ended_grab_closes_the_chain_and_forgets_the_press() {
            const panel = popup("panel", first, 0), child = menu("child", panel, 0);
            PopupGrab.join(panel);
            PopupGrab.join(child);
            PopupGrab.barPressed(first, Qt.point(5, 5), "panel");
            PopupGrab.grab.cleared();
            compare(panel.visible, false);
            compare(panel.asked, 0, "the chain unmaps at once");
            compare(PopupGrab.grab, null);
            compare(PopupGrab.pressedBar, null);
            const next = popup("next", first, 0);
            PopupGrab.join(next);
            next.visible = false;
            compare(PopupGrab.grab, null, "a later chain leaves no grab");
        }

        function test_a_hold_with_no_release_ends_data() {
            return [{ tag: "the bar goes" }, { tag: "the mouse goes" }];
        }
        function test_a_hold_with_no_release_ends(data) {
            const panel = popup("panel", first, 0);
            PopupGrab.join(panel);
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
            list.visible = true;
            compare(PopupGrab.members.length, data.shares ? 1 : 0);
            compare(host.scope.catcher !== null, data.native, "the catcher");
            list.visible = false;
            compare(PopupGrab.members.length, 0);
            list.visible = true;
            host.destroy();
            tryVerify(() => PopupGrab.members.length === 0, 1000, "a popup destroyed while open leaves");
        }
    }
}
