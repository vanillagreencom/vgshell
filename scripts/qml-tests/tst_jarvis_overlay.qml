import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Appearance.js" as Appearance
import "../../shell/plugins/vgs.jarvis/Session.js" as Session

// Jarvis's overlay and the pointer: the passive layer's input region holds
// the orb's hit square only while the overlay is active, More shows only
// while the pointer rests on the orb in an active state and stays on the
// way to it, Stop shows while work can be stopped, More's menu and a right
// click hold the bar menu's entries, which send their keys' intents or open
// the Keys section, and the orb draws at the look's 102 px canvas.
// scripts/smoke/rows/jarvis-bubble.sh checks the region and the popup.
Item {
    id: root
    width: 640
    height: 720

    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })
    property var intents: []
    property var pages: []

    QtObject {
        id: service
        property var sessionState: null
        property var microphoneMute: ({ kind: "ready", muted: false })
        property bool bubbleWanted: true
        property string focusedOutput: "unit"
        property bool callPlaced: true
        property var consoleBox: null
        property int hoverDelay: 500
        property string consoleKey: ""
        property string placementKey: ""
        property var effectiveKeys: ({ stop: "SUPER+CTRL+X", confirm: "SUPER+CTRL+Y" })
        property var values: ({})
        property string orbPlace: "bottom"
        property var shell: ({ settings: { voiceProvider: "local", orbStyle: "glass-bead", orbPlace: service.orbPlace }, status: { values: service.values }, surfaces: { openPage: (page, tab) => { root.pages = root.pages.concat([page + "/" + tab]); return "ok"; } } })
        function attachBubble(item) {}
        function detachBubble(item) {}
        function intent(name) { root.intents = root.intents.concat([name]); }
        function shownApproval(item, hold) {}
        function cancelApproval(hold) {}
        function confirmApproval(hold, how) {}
    }

    Bubble { id: bubble; width: root.width; height: root.height; screen: ({ name: "unit" }); service: service }

    function session(over) {
        const s = Object.assign(JSON.parse(JSON.stringify(Session.initial())), { gen: 1, gate: { kind: "up" }, barIndicator: { kind: "present", gen: 1 } });
        for (const key in over) s[key] = over[key];
        return s;
    }
    readonly property var listening: session({ capture: { kind: "open", gen: 1, op: 2, mode: "hold" }, conversation: { kind: "active", purpose: "conversation" } })

    UnitCase {
        name: "jarvis-overlay"
        when: windowShown

        function all(item, out) {
            for (const child of item.children) {
                out.push(child);
                all(child, out);
            }
            return out;
        }
        function named(name) {
            const found = all(bubble, []).filter(item => item.objectName === name);
            verify(found.length === 1, "one item named " + name);
            return found[0];
        }
        function iconRow() {
            const found = all(bubble, []).filter(item => item.children.some(child => child.entry !== undefined && child.entry.intent === "more"));
            verify(found.length === 1, "one icon row");
            return found[0];
        }
        function icon(intent) { return iconRow().children.find(child => child.entry !== undefined && child.entry.intent === intent); }
        function orb() {
            const found = all(bubble, []).filter(item => item.phase !== undefined && item.capture !== undefined && item.playback !== undefined);
            verify(found.length === 1, "one orb");
            return found[0];
        }
        function menu() {
            const found = all(bubble, []).filter(item => item.triggerCurrent !== undefined && item.items !== undefined);
            return found.length === 1 ? found[0] : null;
        }
        function holdsOrb() { return bubble.inputItems.some(item => item.objectName === "orbHit"); }
        function orbCentre() { const o = orb(); return o.mapToItem(root, o.width / 2, o.height / 2); }
        function away() { mouseMove(root, root.width - 1, 0); }
        // The overlay in STATE once its lines are laid out, which Qt does
        // on the next frame.
        function put(state) {
            service.sessionState = state;
            verify(renderedFrame(root), "the window draws the overlay");
        }

        function init() {
            UnitTheme.reset();
            root.intents = [];
            root.pages = [];
            service.sessionState = null;
            service.orbPlace = "bottom";
            service.values = {};
            service.microphoneMute = { kind: "ready", muted: false };
            away();
            const open = menu();
            if (open !== null) open.close();
            tryCompare(bubble, "iconOpacity", 0, 2000);
        }

        // An open conversation takes the pointer on the orb even between
        // turns; a closed conversation takes none.
        function test_only_an_active_overlay_takes_the_orb_data() {
            return [
                { tag: "conversation open at rest", state: root.session({ conversation: { kind: "active", purpose: "conversation" } }), takes: true },
                { tag: "getting ready", state: root.session({}), takes: false },
                { tag: "stopping", state: root.session({ gate: { kind: "down" } }), takes: false },
                { tag: "listening", state: root.listening, takes: true },
                { tag: "thinking", state: root.session({ conversation: { kind: "active", purpose: "conversation" }, turn: { kind: "thinking" } }), takes: true },
                { tag: "acting", state: root.session({ conversation: { kind: "active", purpose: "conversation" }, action: { kind: "running", cancellation: { kind: "available" } } }), takes: true },
                { tag: "speaking", state: root.session({ conversation: { kind: "active", purpose: "conversation" }, playback: { kind: "playing" } }), takes: true },
                { tag: "a fault", state: root.session({ fault: { kind: "error", reason: "device-lost", category: "other" } }), takes: true }
            ];
        }

        function test_only_an_active_overlay_takes_the_orb(data) {
            put(data.state);
            compare(holdsOrb(), data.takes);
            if (!data.takes) {
                verify(bubble.inputItems.every(item => item.objectName !== "iconBridge"), "no icon row's input");
                return;
            }
            const hit = named("orbHit");
            const side = Math.min(root.look.layout.hit, 2 * bubble.drawnRadius(orb().width));
            compare(hit.width, side);
            compare(hit.height, side);
            const centre = orbCentre();
            const box = hit.mapToItem(root, 0, 0);
            compare(box.x + hit.width / 2, centre.x);
            compare(box.y + hit.height / 2, centre.y);
        }

        // The orb draws at the look's canvas, 102 px, and the icon row's capsule stands the plates'
        // gap right of what the orb draws. Stop is level with the orb.
        // More keeps the next place down even when it stands alone.
        function test_the_orb_draws_at_102_px() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            put(root.listening);
            compare(orb().width, 102);
            compare(orb().height, 102);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1, 100);
            const capsule = named("iconPill");
            // The orb draws nothing in the outer share of its canvas past
            // the look's reach, a whole number of pixels.
            const inset = Math.round((1 - root.look.orb.reach) * orb().width / 2);
            compare(capsule.x, orb().x + orb().width - inset + root.look.plate.gap);
            const stop = named("orbStop");
            const more = named("orbMore");
            const middle = item => item.mapToItem(root, 0, item.height / 2).y;
            compare(stop.visible, false);
            compare(more.visible, true);
            fuzzyCompare(middle(capsule), centre.y + stop.height, 0.5);
            fuzzyCompare(middle(more), centre.y + stop.height, 0.5);
            put(root.session({ conversation: root.listening.conversation,
                turn: { kind: "thinking", gen: 1, op: 3, deadline: 70 } }));
            tryCompare(stop, "visible", true);
            fuzzyCompare(middle(stop), centre.y, 0.5);
            fuzzyCompare(middle(more), centre.y + stop.height, 0.5);
        }

        // The icon row shows while the pointer rests on the orb in an
        // active state, and goes the look's hold after the pointer leaves;
        // at motion scale 0 it shows and goes with no fade. A closed
        // conversation shows no icons.
        function test_the_icons_show_only_under_the_pointer_data() {
            return [{ tag: "listening", state: root.listening, shows: true },
                    { tag: "conversation closed", state: root.session({}), shows: false }];
        }

        function test_the_icons_show_only_under_the_pointer(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            put(data.state);
            compare(iconRow().visible, false);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            if (!data.shows) {
                wait(100);
                compare(iconRow().visible, false);
                compare(bubble.iconOpacity, 0);
                return;
            }
            tryCompare(bubble, "iconOpacity", 1, 100, "no fade at motion scale 0");
            compare(iconRow().visible, true);
            verify(bubble.inputItems.some(item => item.objectName === "iconBridge"), "the icon row takes input while it shows");
            away();
            compare(bubble.iconOpacity, 1, "the hold keeps the row");
            tryCompare(bubble, "iconOpacity", 0, root.look.icon.hold + 200);
            compare(iconRow().visible, false);
        }

        // At motion scale 1 the row fades in over the look's fade.
        function test_the_icons_fade_in() {
            put(root.listening);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryVerify(() => bubble.iconOpacity > 0 && bubble.iconOpacity < 1, root.look.icon.fade, "the row is mid-fade");
            tryCompare(bubble, "iconOpacity", 1, root.look.icon.fade + 200);
        }

        // The way from the orb to an icon keeps the row: the bridge holds
        // the pointer, and a path that cuts the corner past both the hit
        // square and the bridge keeps it for the look's hold.
        function test_the_way_to_an_icon_keeps_the_row() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            put(root.listening);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1, 100);
            const bridge = named("iconBridge");
            const halfHit = named("orbHit").width / 2;
            const right = bridge.mapToItem(root, bridge.width, bridge.height / 2);
            verify(right.x > centre.x + halfHit, "the bridge reaches beyond the hit square");
            mouseMove(root, (centre.x + halfHit + right.x) / 2, right.y);
            wait(root.look.icon.hold + 100);
            compare(bubble.iconOpacity, 1, "the bridge holds the row");
            // Right of the hit square and above the bridge: neither holds it.
            mouseMove(root, centre.x + halfHit + 10, bridge.mapToItem(root, 0, 0).y - 10);
            verify(!bubble.pointerOver, "the corner is past the square and the bridge");
            compare(bubble.iconOpacity, 1, "the corner keeps the row for the hold");
            const more = icon("more");
            mouseMove(more, more.width / 2, more.height / 2);
            tryCompare(more, "hovered", true);
            wait(root.look.icon.hold + 100);
            compare(bubble.iconOpacity, 1, "an icon holds the row");
            mouseClick(more);
            tryCompare(bubble, "menuOpened", true, 1000, "More opens its menu");
            menu().close();
        }

        function test_the_pointer_reaches_more_without_leaving_input_data() {
            const rows = [];
            for (const place of ["bottom", "top"]) {
                rows.push({ tag: place + " listening", place: place, state: root.listening, stop: false });
                rows.push({ tag: place + " thinking", place: place, stop: true, state: root.session({
                    conversation: root.listening.conversation, turn: { kind: "thinking", gen: 1, op: 3, deadline: 70 }
                }) });
            }
            return rows;
        }

        function test_the_pointer_reaches_more_without_leaving_input(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            service.orbPlace = data.place;
            put(data.state);
            compare(bubble.atTop, data.place === "top");
            tryCompare(named("orbStop"), "visible", data.stop);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1);
            const more = named("orbMore");
            verify(renderedFrame(more), "the capsule and bridge are drawn");
            const target = more.mapToItem(root, more.width / 2, more.height / 2);
            const hit = named("orbHit");
            const bridge = named("iconBridge");
            const press = named("iconPress");
            const path = [hit, bridge, press];
            function move(x, y) {
                const point = data.tag + " at " + x + "," + y;
                verify(path.some(item => {
                    const at = item.mapFromItem(root, x, y);
                    return bubble.inputItems.includes(item) && at.x >= 0 && at.x < item.width
                        && at.y >= 0 && at.y < item.height;
                }), "input gap " + point);
                mouseMove(root, x, y);
                verify(bubble.pointerOver, "lost hover " + point);
                verify(more.visible, "More disappeared " + point);
            }
            // With More alone the bridge starts below the centre. Move down
            // inside the square first, then cross both seams a pixel at a time.
            for (let y = centre.y + 1; y <= target.y; ++y)
                move(centre.x, y);
            const crossing = bridge.mapToItem(root, bridge.width / 2, bridge.height / 2).x;
            for (let x = centre.x + 1; x <= target.x; ++x) {
                move(x, target.y);
                if (x === Math.round(crossing)) {
                    wait(root.look.icon.hold + 100);
                    verify(bubble.pointerOver && more.visible, "the bridge holds More past the timeout");
                }
            }
            tryCompare(more, "hovered", true);
            wait(root.look.icon.hold + 100);
            verify(more.visible && more.hovered, "More holds its own hover");
        }

        // Stop on the capsule, and each entry of More's menu, reads its
        // Jarvis menu entry's label, which names its next action in every
        // mute state, and sends that entry's intent.
        function test_each_control_names_and_sends_its_menu_entry_data() {
            return [
                { tag: "the microphone, on", state: {}, microphone: false, intent: "microphone-mute", label: "Mute microphone" },
                { tag: "the microphone, muted", state: {}, microphone: true, intent: "microphone-mute", label: "Unmute microphone" },
                { tag: "the voice, on", state: { voiceMute: { kind: "off" } }, intent: "voice-mute", label: "Mute Jarvis's voice" },
                { tag: "the voice, muted", state: { voiceMute: { kind: "on" } }, intent: "voice-mute", label: "Unmute Jarvis's voice" },
                { tag: "Stop", state: { turn: { kind: "thinking" } }, intent: "stop", label: "Stop Jarvis", capsule: true },
                { tag: "Close", state: {}, intent: "close", label: "Close Jarvis" }
            ];
        }

        function test_each_control_names_and_sends_its_menu_entry(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const over = { capture: { kind: "open", gen: 1, op: 2, mode: "hold" }, conversation: { kind: "active", purpose: "conversation" } };
            for (const key in data.state) over[key] = data.state[key];
            put(root.session(over));
            if (data.microphone !== undefined) service.microphoneMute = { kind: "ready", muted: data.microphone };
            if (data.capsule) {
                const button = icon(data.intent);
                verify(button !== undefined && button.visible, "Stop stands on the capsule with no hover");
                compare(button.label, data.label);
                verify(renderedFrame(iconRow()), "the available controls draw");
                mouseClick(button);
                compare(JSON.stringify(root.intents), JSON.stringify([data.intent]));
                return;
            }
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1, 100);
            verify(renderedFrame(iconRow()));
            mouseClick(icon("more"));
            const open = menu();
            verify(open !== null, "More's menu is built");
            tryCompare(open, "opened", true);
            const index = bubble.menuEntries.findIndex(entry => entry.intent === data.intent);
            verify(index !== -1, "More's menu holds " + data.intent);
            compare(bubble.menuEntries[index].label, data.label);
            open.items()[index].triggered();
            compare(JSON.stringify(root.intents), JSON.stringify([data.intent]));
        }

        function test_more_and_right_click_offer_presentation_data() {
            return [
                { tag: "Hide with More", more: true },
                { tag: "Hide with right click", more: false }
            ];
        }

        function test_more_and_right_click_offer_presentation(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            put(root.listening);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1);
            verify(!icon("stop").visible, "a listening call offers no Stop");
            verify(bubble.menuEntries.some(entry => entry.intent === "close"), "Close remains available while listening");
            verify(renderedFrame(iconRow()), "the available controls draw");
            if (data.more) mouseClick(icon("more"));
            else mouseClick(root, centre.x, centre.y, Qt.RightButton);
            const open = menu();
            verify(open !== null, "the menu is built");
            tryCompare(open, "opened", true);
            compare(bubble.menuTexts.length, bubble.menuEntries.length, "the menu draws every entry");
            compare(bubble.menuEntries.map(entry => entry.intent || entry.page),
                ["voice-mute", "microphone-mute", "close", "new-conversation", "hide", "vgs.jarvis"]);
            open.items()[bubble.menuEntries.findIndex(entry => entry.intent === "hide")].triggered();
            compare(root.intents, ["hide"]);
        }

        function test_right_click_at_the_capsule_bottom_data() {
            const rows = [];
            for (const place of ["bottom", "top"])
                for (const target of ["iconPill", "iconBridge"])
                    rows.push({ tag: place + " " + target, place: place, target: target });
            return rows;
        }

        function test_right_click_at_the_capsule_bottom(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            service.orbPlace = data.place;
            put(root.listening);
            compare(bubble.atTop, data.place === "top");
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1);
            const target = named(data.target);
            verify(renderedFrame(target), "More's capsule and bridge are ready");
            mouseClick(target, target.width / 2, target.height - 4, Qt.RightButton);
            tryCompare(bubble, "menuOpened", true, 1000, data.tag + ": the lower edge opens the menu");
        }

        // The held request's card and the fault's; tst_jarvis_plates.qml
        // holds the status line's.
        function cards() {
            return [
                { tag: "a permission question", over: { approval: { kind: "held", id: "fixture", gen: 1, digest: "fixture",
                    purpose: "action", tool: "fixture", text: "Allow fixture?", physical: true, verb: "Allow", destructive: false } } },
                { tag: "a fault card", over: { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } } }
            ];
        }
        function putCard(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            put(root.session(Object.assign({ conversation: { kind: "active", purpose: "conversation" } }, data.over)));
            verify(named("textCard").visible, "the card stands under the orb");
            compare(bubble.iconsShown, false);
        }

        // The host maps the plates in a window at `plateBounds` and shifts
        // them inside it by the same origin (LayerHost.qml), so a card holds
        // its place on the screen only while both its own place and those
        // bounds hold. The bounds keep room for the capsule the hover shows.
        function test_a_hover_leaves_the_card_in_place_data() { return cards(); }
        function test_a_hover_leaves_the_card_in_place(data) {
            putCard(data);
            const boxOf = item => item.mapToItem(bubble, 0, 0, item.width, item.height);
            const place = () => {
                const box = boxOf(named("textCard"));
                const window = bubble.plateBounds;
                return JSON.stringify({ card: [box.x, box.y, box.width, box.height], window: [window.x, window.y, window.width, window.height] });
            };
            const resting = place();
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1, 100);
            verify(renderedFrame(root));
            compare(place(), resting, "the pointer onto the orb moves neither the card nor its window");
            const capsule = boxOf(named("iconPill"));
            const bounds = bubble.plateBounds;
            verify(capsule.x >= bounds.x && capsule.y >= bounds.y && capsule.x + capsule.width <= bounds.x + bounds.width
                && capsule.y + capsule.height <= bounds.y + bounds.height, "the window holds the whole capsule");
            away();
            tryCompare(bubble, "iconsShown", false, root.look.icon.hold + 200);
            verify(renderedFrame(root));
            compare(place(), resting, "the pointer off the orb moves neither the card nor its window");
        }

        // The three-dot menu keeps the controls it opened from, over either
        // card, until it closes. The pointer leaves the orb before the menu
        // opens, inside the look's hold: Qt sends a move over this window to
        // the open popup first (6.12.1 qguiapplication.cpp
        // processMouseEvent), so a later move need not reach the overlay. The
        // overlay then reads no pointer, as while it is inside the menu.
        function test_the_open_menu_keeps_the_controls_data() { return cards(); }
        function test_the_open_menu_keeps_the_controls(data) {
            putCard(data);
            const centre = orbCentre();
            mouseMove(root, centre.x, centre.y);
            tryCompare(bubble, "iconOpacity", 1, 100);
            away();
            verify(!bubble.pointerOver, "the pointer is off the orb and its controls");
            icon("more").clicked();
            compare(bubble.menuOpened, true);
            wait(root.look.icon.hold + 100);
            compare(bubble.menuOpened, true, "the menu is still open past the hold");
            compare(bubble.pointerOver, false);
            compare(bubble.iconOpacity, 1, "the open menu keeps the controls");
            compare(iconRow().visible, true);
            menu().close();
            tryCompare(bubble, "iconsShown", false, root.look.icon.hold + 200, "the controls go once the menu closes");
        }

        function test_microphone_unavailable_disables_its_entry() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            put(root.listening);
            service.microphoneMute = { kind: "unavailable" };
            const entry = () => bubble.menuEntries.find(row => row.intent === "microphone-mute");
            const intents = bubble.menuEntries.map(row => row.intent);
            verify(intents.indexOf("voice-mute") < intents.indexOf("microphone-mute"), "voice comes before system microphone");
            verify(entry().disabledReason !== "");
            bubble.runEntry(entry());
            compare(root.intents.length, 0, "an unavailable source cannot toggle");
            service.microphoneMute = { kind: "ready", muted: true };
            compare(entry().disabledReason, "");
            compare(bubble.active, true, "system mute leaves an open conversation active");
            compare(bubble.orbName, "Microphone muted", "the orb's name says the microphone is muted");
            compare(displayedTextItems(bubble).filter(item => displayedText(item) === "Microphone muted" && bubble.drawn(item)).length, 0,
                "the orb's muted look shows it, with no card");
        }

        // Closing through a shortcut dismisses an open orb menu as the layer leaves.
        function test_close_while_the_menu_is_open() {
            put(root.session({ fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } }));
            // The fault's step, the card's one line.
            const lines = displayedTextItems(bubble).filter(item => item instanceof LinkText && bubble.drawn(item));
            compare(lines.length, 1);
            const line = lines[0];
            mouseClick(line, line.width / 2, line.height / 2, Qt.RightButton);
            tryCompare(bubble, "menuOpened", true);
            service.bubbleWanted = false;
            compare(bubble.wanted, false);
            compare(bubble.inputItems.length, 0);
            tryCompare(bubble, "shown", false, 2000);
            tryCompare(bubble, "menuOpened", false);
            service.bubbleWanted = true;
        }

        // A closed conversation opens no orb menu; the bar menu remains
        // available.
        function test_a_still_overlay_opens_no_menu() {
            put(root.session({}));
            const centre = orbCentre();
            mouseClick(root, centre.x, centre.y, Qt.RightButton);
            verify(renderedFrame(root));
            compare(bubble.menuOpened, false);
        }

        function test_hidden_overlay_has_only_required_content_data() {
            return [
                { tag: "listening", regions: { capture: { kind: "open", gen: 1, op: 2, mode: "conversation" } }, required: false },
                { tag: "speaking with muted voice", regions: { playback: { kind: "playing" } }, required: false },
                { tag: "speaking with voice", regions: { playback: { kind: "playing" }, voiceMute: { kind: "off" } }, required: false },
                { tag: "rest", regions: {}, required: false },
                { tag: "fault", regions: { fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } }, required: true },
                { tag: "held", regions: { approval: { kind: "held", id: "fixture", gen: 1, digest: "fixture",
                    purpose: "action", tool: "fixture", text: "Allow fixture?", physical: true, verb: "Allow", destructive: false } }, required: true }
            ];
        }
        function test_hidden_overlay_has_only_required_content(data) {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const caption = { gen: 1, role: "assistant", text: "Hidden answer" };
            // Replacing the var publishes its changed object; a nested write
            // does not notify bindings: https://doc.qt.io/qt-6/qml-var.html
            service.values = { transcript: caption };
            put(root.session({ conversation: { kind: "active", purpose: "conversation" }, voiceMute: { kind: "on" } }));
            compare(bubble.caption.text, caption.text, "the published caption reaches the overlay");
            compare(bubble.answerText, caption.text, "the same caption is eligible while shown");
            const words = all(bubble, []).filter(item => item instanceof Words);
            compare(words.length, 1, "read the actual Words view");
            // The bubble hands Words its look's values, as Words takes no look.
            const look = bubble.look;
            compare([words[0].window, words[0].stepDuration, words[0].fadeDuration, words[0].liftDuration],
                [look.words.lines, look.words.step, look.words.fade, look.words.lift], "the look's window and pace");
            compare([words[0].newestOpacity, words[0].middleOpacity, words[0].oldestOpacity],
                [look.words.newest, look.words.middle, look.words.oldest], "the look's line opacities");
            compare([String(words[0].newestInk), String(words[0].olderInk)],
                [String(Qt.color(look.ink.text)), String(Qt.color(look.ink.text))], "the look's message ink");
            compare(words[0].horizontalAlignment, Text.AlignHCenter, "centred lines");
            tryCompare(words[0], "shown", caption.text);
            verify(words[0].visible, "the shown muted reply draws before Hide");
            put(root.session(Object.assign({ visibility: { kind: "hidden" }, voiceMute: { kind: "on" },
                conversation: { kind: "active", purpose: "conversation" } }, data.regions)));
            compare(orb().visible, false);
            compare(orb().active, false);
            compare(bubble.answerText, "");
            compare(words[0].text, "", "hidden assistant content never reaches Words");
            compare(words[0].visible, false);
            compare(bubble.iconsShown, false);
            compare(bubble.capturePresented, false, "required text never claims to be the orb indicator");
            compare(JSON.stringify(all(bubble, []).filter(item => item.glassSurface === true && item.visible).map(item => item.objectName)),
                data.required ? '["textCard"]' : "[]", "no capsule or words card remains");
            compare(holdsOrb(), false);
            if (!data.required) {
                compare(bubble.inputItems.length, 0, "hidden content has no pointer region");
                return;
            }
            verify(bubble.inputItems.length > 0, "required content remains actionable");
            // With the orb hidden no hover shows the capsule, so the card's
            // window keeps no place for it: its edge nearest the orb is the
            // card's painted edge, rounded out to a whole pixel, 0.01 being
            // the sums' own error. Its sides keep the card's widest width,
            // the look's prompt width, on purpose: the box fits its text and
            // moves its width when its state changes, and the window keeps
            // still through that move (plateBounds). The far edge keeps the
            // room the card took since it opened.
            const card = named("textCard");
            const box = card.mapToItem(bubble, 0, 0, card.width, card.height);
            const out = card.paintOutset;
            const bounds = bubble.plateBounds;
            const side = Math.max(0, (named("overlay").promptWidth + 2 * bubble.look.plate.card.paddingX - card.width) / 2);
            for (const gap of [box.x - out - bounds.x, bounds.x + bounds.width - box.x - box.width - out])
                verify(gap > -0.01 && gap < side + 1.01, "the card's window stands " + gap + " past its side, " + side + " kept for its widest width");
            const near = bounds.y + bounds.height - box.y - box.height - out;
            verify(near > -0.01 && near < 1.01, "the card's window stands " + near + " past its edge nearest the orb");
            verify(box.y - out - bounds.y > -0.01, "the window holds the card's far edge");
            if (data.tag === "held") {
                verify(bubble.approvalWhole, "the held question still draws whole");
                compare(named("overlay").height > 0, true);
            } else verify(bubble.fault !== null);
            const show = bubble.menuEntries.find(row => row.intent === "show");
            verify(show !== undefined && show.disabledReason === "");
            bubble.runEntry(show);
            compare(JSON.stringify(root.intents), '["show"]');
        }
    }
}
