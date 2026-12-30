import QtQuick
import QtTest
import Quickshell
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.jarvis"
import "../../shell/plugins/vgs.jarvis/Appearance.js" as Appearance
import "../../shell/plugins/vgs.jarvis/Session.js" as Session

// Jarvis's overlay stands on plates of the shared glass, with nothing
// behind the orb. In each state and both modes every plate draws the glass
// pass, whole and clear of the others and of what the orb draws by the
// look's gap, and holds its content inside its padding, which is no less
// than its rim; the card follows the words' lines shown; without glass each
// plate draws the look's own solid. The drawn bubble is read over white and
// over black under scripts/qml-unit.sh's software OpenGL, which draws the
// shaders: a plate's body is the style's fill over the wallpaper, above the
// compositor's blur threshold, and the look judges its inks on the drawn
// glass's ground. Each orb style's motion is continuous across its clocks'
// wraps, and its disc draws whole over white and black. The window is
// transparent, as the shell's layers are, since glass draws only there
// (GlassSurface.drawn). A held request paints no frame before its console
// answer.
Item {
    id: root
    width: 1180
    height: 740

    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })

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
        property var shell: ({ settings: { voiceProvider: "local", orbStyle: "glass-bead", orbPlace: service.orbPlace },
            status: { values: service.values }, surfaces: { openPage: () => "ok" } })
        function attachBubble(item) {}
        function detachBubble(item) {}
        function intent(name) {}
        property var acknowledged: []
        function shownApproval(item, hold) { acknowledged = acknowledged.concat([hold]); }
        function cancelApproval(hold) {}
        function confirmApproval(hold, how) {}
    }

    Rectangle { id: ground; anchors.fill: parent; color: "#ffffff" }
    // The layer's width: a narrow one puts the screen's edges near the
    // content.
    property real layerWidth: width
    Bubble { id: bubble; width: root.layerWidth; height: root.height; screen: ({ name: "unit" }); service: service }
    // The host window of a layer that has presented its first frame, on a
    // compositor that presents every frame: each swap of the test window
    // is submitted and then presented, as OverlaySurface forwards the
    // engine's feedback. The engine numbers no frame while presentation
    // is unavailable.
    QtObject {
        id: presentedHost
        property bool presented: true
        property bool visible: true
        property bool presentationAvailable: true
        property int frames: 0
        signal feedbackSubmitted(int serial)
        signal feedbackPresented(int serial)
        signal feedbackDiscarded(int serial)
        property Connections swaps: Connections {
            target: root.Window.window
            function onFrameSwapped() {
                if (!presentedHost.presentationAvailable) return;
                presentedHost.frames++;
                presentedHost.feedbackSubmitted(presentedHost.frames);
                presentedHost.feedbackPresented(presentedHost.frames);
            }
        }
    }

    // One orb over a mid grey, where a style's light and its shadow both
    // show, shown for the wrap test alone. Its canvas is half the look's,
    // which keeps the software renderer's frames quick; at motion scale 0
    // its clocks stay where the test sets them.
    Item {
        id: wrapStage
        visible: false
        z: 1
        width: wrapOrb.width
        height: wrapOrb.height
        Rectangle { id: wrapGround; anchors.fill: parent; color: "#808080" }
        ParticleOrb { id: wrapOrb; width: 128; height: 128; look: root.look; style: "glass-bead"; phase: "listening" }
    }

    function session(over) {
        const s = Object.assign(JSON.parse(JSON.stringify(Session.initial())), { gen: 1, gate: { kind: "up" } });
        for (const key in over) s[key] = over[key];
        return s;
    }
    function held(text, physical, tool = "files.move") {
        return session({ conversation: { kind: "active", purpose: "conversation" },
            approval: { kind: "held", id: "a", gen: 1, op: 2, digest: "d", purpose: "action", tool: tool,
                physical: physical, verb: tool === "fleet.forward" ? "Forward" : "Move", destructive: false, text: text } });
    }

    UnitCase {
        name: "jarvis-plates"
        when: windowShown

        function init() {
            root.Window.window.color = "transparent";
            UnitTheme.reset();
            Theme.appearanceInput = "";
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            root.layerWidth = root.width;
            ground.color = "#ffffff";
            service.bubbleWanted = true;
            service.callPlaced = true;
            service.orbPlace = "bottom";
            service.consoleBox = null;
            service.consoleKey = "";
            service.placementKey = "";
            service.acknowledged = [];
            service.values = {};
            service.sessionState = null;
            mouseMove(root, 1, 1);
        }
        function cleanup() { QsWindow.window = null; }
        function all(item, out) {
            for (const child of item.children) {
                out.push(child);
                all(child, out);
            }
            return out;
        }
        function named(name) { return all(bubble, []).find(item => item.objectName === name); }

        // Service publishes the existing asynchronous console answer after
        // the hold arrives. Pixels from the window must stay empty until
        // then; this file's software OpenGL paints the real shadow layers.
        // A console over the orb's place moves neither the orb nor the card.
        function test_a_late_console_answer_gates_the_first_painted_frame_data() {
            const rows = [];
            for (const light of [false, true])
                for (const result of ["over-console", "none"])
                    rows.push({ tag: (light ? "light-" : "dark-") + result, light: light, result: result });
            return rows;
        }

        function test_a_late_console_answer_gates_the_first_painted_frame(data) {
            if (data.light) compare(UnitTheme.override({ scheme: { mode: "light" }, motion: { scale: 0 } }), "ok");
            QsWindow.window = presentedHost;
            service.bubbleWanted = false;
            verify(renderedFrame(root));
            const empty = grabImage(root);
            service.placementKey = "1:a";
            service.sessionState = root.held("Delete draft.txt?\n/home/fixture/draft.txt", true);
            service.bubbleWanted = true;
            const overlay = named("overlay");
            verify(overlay !== undefined);
            for (let frame = 0; frame < 2; frame++) {
                verify(renderedFrame(root), "the window paints while the console answer is pending");
                verify(grabImage(root).equals(empty), "no bottom frame paints before the current hold's console answer");
                compare(service.acknowledged.length, 0, "an unplaced hold is not acknowledged");
            }
            const over = { output: "unit", x: 0, y: 0, width: root.width, height: root.height };
            service.consoleBox = data.result === "over-console" ? over : null;
            service.consoleKey = service.placementKey;
            verify(renderedFrame(root), "the first ready frame paints");
            verify(!grabImage(root).equals(empty), "the answered hold paints its prompt");
            const placed = [overlay.x, overlay.y];
            const still = () => compare([overlay.x, overlay.y], placed, "the orb's box stays where it first painted");
            tryVerify(() => service.acknowledged.some(hold => hold.id === "a"), 2000, "the placed frame acknowledges the hold");

            // A later window event retains this hold's consoleKey, so its
            // read keeps the card painted and re-places it on completion.
            verify(renderedFrame(root));
            verify(!grabImage(root).equals(empty), "a same-hold read keeps the card painted");
            service.consoleBox = data.result === "over-console" ? null : over;
            verify(renderedFrame(root));
            verify(!grabImage(root).equals(empty), "a moved console does not hide the card");
            still();

            service.placementKey = "1:b";
            const next = root.held("Delete notes.txt?\n/home/fixture/notes.txt", true);
            next.approval.id = "b";
            service.sessionState = next;
            verify(renderedFrame(root));
            verify(grabImage(root).equals(empty), "a new hold cannot use the previous hold's placement");
        }

        function test_each_swapped_frame_keeps_its_placement_data() {
            return [
                { tag: "preview", preview: true, path: ["hidden", "centre", "hidden"] },
                { tag: "preview at top", preview: true, top: true, path: ["hidden", "top", "hidden"] },
                { tag: "Talk", path: ["hidden", "centre", "hidden"] },
                { tag: "held call", path: ["hidden", "centre", "hidden"] },
                { tag: "open and close Chat while thinking", path: ["hidden", "centre", "hidden"] }
            ];
        }
        function test_each_swapped_frame_keeps_its_placement(data) {
            const preview = data.preview === true, heldExit = data.tag === "held call";
            const thinking = data.tag === "open and close Chat while thinking";
            QsWindow.window = presentedHost;
            service.bubbleWanted = false;
            service.callPlaced = false;
            tryCompare(bubble, "shown", false);
            service.orbPlace = data.top ? "top" : "bottom";
            verify(renderedFrame(root));
            compare(bubble.lastPlacement, null, "the hidden layer retains no preceding placement");
            const empty = grabImage(root);
            compare(UnitTheme.override({ motion: { scale: 1 } }), "ok");
            const call = root.session({ conversation: { kind: "active", purpose: preview ? "preview" : "conversation" },
                turn: { kind: thinking ? "thinking" : "none" }, playback: { kind: preview ? "playing" : "idle" } });
            const side = { output: "unit", x: root.width / 2, y: 0, width: root.width / 2, height: root.height };
            const win = root.Window.window, disc = orb();
            let polished, synchronized;
            const swapped = [];
            // The unit window stays mapped. Pair each polish with its sync
            // and swap so assertions include intermediate animation frames.
            const polish = () => {
                const pos = disc.mapToItem(root, disc.width / 2, disc.height / 2);
                const location = Math.abs(pos.x - root.width / 2) > 0.5 ? "side" : pos.y < root.height / 2 ? "top" : "centre";
                const place = !bubble.visible ? "hidden" : disc.width !== root.look.orb.size ? "wrong-size" : location;
                polished = { place: place, x: pos.x, size: disc.width };
            };
            const sync = () => { synchronized = polished; };
            const swap = () => { if (synchronized !== undefined) swapped.push(synchronized); };
            const observed = () => swapped.map(frame => frame.place)
                .filter((place, index, places) => index === 0 || place !== places[index - 1]);
            win.afterAnimating.connect(polish);
            win.afterSynchronizing.connect(sync);
            win.frameSwapped.connect(swap);
            try {
                service.sessionState = call;
                service.bubbleWanted = true;
                verify(renderedFrame(root));
                verify(grabImage(root).equals(empty), "the opening waits for a readable console");
                service.consoleBox = thinking ? null : side;
                service.callPlaced = true;
                tryCompare(bubble, "rest", 1);
                verify(renderedFrame(root));
                verify(!grabImage(root).equals(empty), "the orb has painted at its first resolved placement");
                if (thinking) {
                    service.consoleBox = side;
                    verify(renderedFrame(root), "Chat opens in front of the thinking orb");
                    service.consoleBox = null;
                    verify(renderedFrame(root), "Chat closes during the same turn");
                } else if (!preview) {
                    const card = root.held("Forward this request?", false, "fleet.forward");
                    service.placementKey = "1:a";
                    service.sessionState = card;
                    verify(renderedFrame(root), "the prior orb remains while the card's read is pending");
                    compare(service.acknowledged.length, 0);
                    service.consoleKey = service.placementKey;
                    verify(renderedFrame(root));
                    if (heldExit) tryVerify(() => service.acknowledged.length > 0);
                    else {
                        service.sessionState = call;
                        verify(renderedFrame(root));
                        service.consoleBox = null;
                        verify(renderedFrame(root));
                        service.consoleBox = side;
                        verify(renderedFrame(root));
                    }
                }
                const exitX = disc.mapToItem(root, disc.width / 2, disc.height / 2).x;
                // A layout change can reach the item before its swap signal.
                // Close only after the final open position and size reached
                // a frame.
                tryVerify(() => {
                    const frame = swapped[swapped.length - 1];
                    return frame !== undefined && frame.place !== "hidden" && Math.abs(frame.x - exitX) < 0.5
                        && frame.size === disc.width;
                }, 1000, "the final open position and size reach a swapped frame");
                const saved = bubble.lastPlacement;
                verify(saved !== null, "the layer records an open frame");
                compare(saved.top, bubble.atTop, "the saved placement keeps the final swapped frame's place");
                // End the call and clear its live inputs in the same event.
                // A top orb must keep that edge on every closing swap, even
                // when the live setting returns to the bottom.
                service.bubbleWanted = false;
                service.callPlaced = false;
                service.sessionState = null;
                service.consoleBox = null;
                service.orbPlace = "bottom";
                verify(bubble.visible, "the exit starts from a visible frame");
                fuzzyCompare(disc.mapToItem(root, disc.width / 2, disc.height / 2).x, exitX, 0.5,
                    "clearing live inputs does not move the closing orb sideways");
                verify(renderedFrame(root));
                tryCompare(bubble, "shown", false);
                verify(renderedFrame(root));
                verify(grabImage(root).equals(empty), "the exit finishes off screen");
                compare(JSON.stringify(observed()), JSON.stringify(data.path),
                    "each presented position from the first draw through the exit");
            } finally {
                win.afterAnimating.disconnect(polish);
                win.afterSynchronizing.disconnect(sync);
                win.frameSwapped.disconnect(swap);
            }
        }

        readonly property string caption: "The meeting moved to Thursday at three, and the room is the same as last week. I added it to your calendar and told Dana you will join a few minutes late."
        readonly property var open: ({ conversation: { kind: "active", purpose: "conversation" } })
        // The states the plates are judged in, each with the plates it shows.
        function poses() {
            const widest = "Move 3 files to Documents?\n~/Downloads/invoices-october/\ninvoice-1031.pdf, invoice-1017.pdf, invoice-1003.pdf";
            return [
                // A playing reply can be stopped: Stop stands beside the orb.
                { tag: "words", caption: caption, state: root.session(Object.assign({ playback: { kind: "playing" }, voiceMute: { kind: "on" } }, open)),
                  plates: ["iconPill", "textCard"] },
                { tag: "one line of words under the pointer", caption: "Done.", hover: true,
                  state: root.session(Object.assign({ playback: { kind: "playing" }, voiceMute: { kind: "on" } }, open)),
                  plates: ["iconPill", "textCard"] },
                { tag: "listening under the pointer", hover: true, state: root.session(Object.assign({ capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }, open)),
                  plates: ["iconPill", "textCard"] },
                // A fault with a step for the user; one a retry repairs is
                // the orb's red look alone (WidgetView.faultStep).
                { tag: "a fault", state: root.session({ fault: { kind: "error", reason: "device-lost target=null from=default microphones=0[]", category: "other" } }),
                  plates: ["textCard"] },
                { tag: "a held request under the pointer", hover: true, state: root.held(widest, true), plates: ["iconPill", "textCard"] }
            ];
        }
        function inBothModes() {
            const rows = [];
            for (const light of [false, true])
                for (const pose of poses()) rows.push(Object.assign({}, pose, { tag: pose.tag + (light ? ", light" : ", dark"), light: light }));
            return rows;
        }
        function orb() { return all(bubble, []).find(item => item.phase !== undefined && item.capture !== undefined); }
        function put(data) {
            if (data.light) compare(UnitTheme.override({ scheme: { mode: "light" }, motion: { scale: 0 } }), "ok");
            QsWindow.window = presentedHost;
            service.values = data.caption ? { transcript: { role: "assistant", gen: 1, text: data.caption } } : {};
            service.sessionState = data.state;
            if (data.hover) {
                verify(renderedFrame(root), "the orb lays out");
                // On the orb, off its centre.
                const away = findChild(bubble, "orbHit").width / 4;
                const point = orb().mapToItem(root, orb().width / 2 + away, orb().height / 2);
                mouseMove(root, point.x, point.y);
                tryCompare(bubble, "iconOpacity", 1, 500);
            } else {
                // The icon row stays the look's hold after the pointer
                // left the orb in an earlier pose.
                tryCompare(bubble, "iconOpacity", 0, root.look.icon.hold + 500);
            }
            // The card's shape settles before it shows (the look's lines.settle).
            tryVerify(() => bubble.card === bubble.cardLive, 2000, "the card settles");
            verify(renderedFrame(root), "the overlay lays out");
        }
        // The shown plates by name, each with its box in the root.
        function plates() {
            const found = {};
            for (const plate of all(bubble, []).filter(item => item.glassSurface === true && item.visible))
                found[plate.objectName] = { item: plate, box: plate.mapToItem(root, 0, 0, plate.width, plate.height) };
            return found;
        }
        function bodyOf(glass) { return glass.children[0]; }
        function edgeOf(glass) { return glass.children[1]; }
        // The glass pass a plate builds: the item of its third child.
        function holderOf(glass) { return glass.children[2]; }
        function passOf(glass) { return holderOf(glass).item; }
        // How far apart two boxes stand; negative where they overlap.
        function apart(a, b) {
            return Math.max(a.x - (b.x + b.width), b.x - (a.x + a.width), a.y - (b.y + b.height), b.y - (a.y + a.height));
        }
        // The box that holds what the orb draws: its canvas less the outer
        // share past the look's reach, a whole number of pixels.
        function orbBox() {
            const canvas = orb().mapToItem(root, 0, 0, orb().width, orb().height);
            const inset = Math.round((1 - root.look.orb.reach) * canvas.width / 2);
            return { x: canvas.x + inset, y: canvas.y + inset, width: canvas.width - 2 * inset, height: canvas.height - 2 * inset };
        }
        // A line's painted box in the root: a centred line draws its
        // glyphs inside its item's width.
        function painted(item) {
            const wide = item.contentWidth !== undefined ? item.contentWidth : Math.min(item.width, item.implicitWidth);
            return item.mapToItem(root, (item.width - wide) / 2, 0, wide, item.height);
        }
        function holds(plate, box, padX, padY, what) {
            verify(box.x >= plate.box.x + padX - 0.5 && box.x + box.width <= plate.box.x + plate.box.width - padX + 0.5
                && box.y >= plate.box.y + padY - 0.5 && box.y + box.height <= plate.box.y + plate.box.height - padY + 0.5,
                what + " at " + JSON.stringify([box.x, box.y, box.width, box.height]) + " stands inside the padding of its plate at "
                + JSON.stringify([plate.box.x, plate.box.y, plate.box.width, plate.box.height]));
        }

        function test_every_plate_draws_as_glass_clear_of_the_others_data() { return inBothModes(); }
        function test_every_plate_draws_as_glass_clear_of_the_others(data) {
            put(data);
            const shown = plates();
            compare(JSON.stringify(Object.keys(shown).sort()), JSON.stringify(data.plates));
            const overlay = named("overlay").mapToItem(root, 0, 0, named("overlay").width, named("overlay").height);
            for (const name in shown) {
                const plate = shown[name];
                verify(plate.item.drawn, name + " draws as glass");
                verify(passOf(plate.item) !== null && passOf(plate.item).visible, name + " draws the glass pass");
                compare(plate.item.surface, "jarvis", name + " is the Glass page's Jarvis row");
                compare(plate.item.opacity, 1, name + " shows whole");
                verify(apart(plate.box, orbBox()) >= root.look.plate.gap, name + " stands " + apart(plate.box, orbBox()) + " from what the orb draws");
                verify(plate.box.x >= 0 && plate.box.x + plate.box.width <= root.width
                    && plate.box.y >= 0 && plate.box.y + plate.box.height <= root.height, name + " stands inside the layer");
                for (const edge of [plate.box.x, plate.box.y, plate.box.width, plate.box.height]) compare(edge, Math.round(edge), name + " stands on whole pixels");
                for (const other in shown) {
                    if (other <= name) continue;
                    const gap = apart(plate.box, shown[other].box);
                    verify(gap >= root.look.plate.gap, name + " and " + other + " stand " + gap + " apart");
                }
            }
        }

        // The status card's window holds what the card paints and keeps the
        // hidden capsule's place, so a hover moves neither.
        function test_a_muted_cards_window_holds_its_place_data() {
            return [{ tag: "dark", light: false }, { tag: "light", light: true }];
        }

        function test_a_muted_cards_window_holds_its_place(data) {
            service.microphoneMute = { kind: "ready", muted: true };
            try {
                // The still orb (motion scale 0) names listening on the card.
                put({ light: data.light, state: root.session(Object.assign({ capture: { kind: "open", gen: 1, op: 2, mode: "hold" } }, open)) });
                const shown = plates();
                compare(Object.keys(shown), ["textCard"]);
                const card = shown.textCard.item;
                const pass = passOf(card);
                verify(pass !== null && pass.visible);
                const paint = pass.mapToItem(root, 0, 0, pass.width, pass.height);
                const asked = bubble.plateBounds;
                const bounds = Qt.rect(asked.x, asked.y, asked.width, asked.height);
                verify(paint.x >= bounds.x && paint.y >= bounds.y && paint.x + paint.width <= bounds.x + bounds.width
                    && paint.y + paint.height <= bounds.y + bounds.height, "the status window contains the shader's full paint bounds");
                verify(bounds.width < bubble.width && bounds.height < bubble.height);
                const centre = orb().mapToItem(root, orb().width / 2, orb().height / 2);
                for (const onOrb of [true, false]) {
                    mouseMove(root, onOrb ? centre.x : 1, onOrb ? centre.y : 1);
                    tryCompare(bubble, "iconOpacity", onOrb ? 1 : 0, root.look.icon.hold + 500);
                    verify(renderedFrame(root));
                    const step = onOrb ? "the pointer onto the orb" : "the pointer off the orb";
                    compare(bubble.plateBounds, bounds, step + " leaves the status window in place");
                    compare(pass.mapToItem(root, 0, 0, pass.width, pass.height), paint, step + " leaves the card in place");
                }
                const crop = createTemporaryQmlObject("import QtQuick; Item { clip: true }", root);
                crop.x = bounds.x;
                crop.y = bounds.y;
                crop.width = bounds.width;
                crop.height = bounds.height;
                const plate = bubble.plateLayer;
                try {
                    plate.parent = crop;
                    plate.x = -bounds.x;
                    plate.y = -bounds.y;
                    verify(renderedFrame(root), "the cropped status card draws");
                    compare(pass.mapToItem(root, 0, 0, pass.width, pass.height), paint, "cropping keeps the card at its original position");
                    const line = bubble.plateInputItems.find(item => item.text === bubble.card.status);
                    verify(line !== undefined, "the status line remains in the plate input mask");
                } finally {
                    plate.parent = bubble;
                    plate.x = 0;
                    plate.y = 0;
                }
            } finally {
                service.microphoneMute = { kind: "ready", muted: false };
            }
        }

        function test_the_plate_is_sized_before_its_window_shows_data() {
            const fault = Object.assign({}, poses().find(pose => pose.tag === "a fault").state, { visibility: { kind: "hidden" } });
            const hold = poses().find(pose => pose.tag === "a held request under the pointer").state;
            return [{ tag: "hidden fault", state: fault }, { tag: "held request", state: hold }];
        }

        function test_the_plate_is_sized_before_its_window_shows(data) {
            const host = createTemporaryQmlObject("import QtQuick; Item { visible: false }", root);
            const plate = bubble.plateLayer;
            try {
                plate.parent = host;
                put(data);
                verify(!plate.visible, "the new plate is beneath an unmapped content item");
                verify(bubble.platesShown, "the new card requests its window");
                const asked = bubble.plateBounds;
                const bounds = Qt.rect(asked.x, asked.y, asked.width, asked.height);
                verify(bounds.width > 0 && bounds.height > 0, "the hidden host can already request a crop");
                host.visible = true;
                verify(renderedFrame(root), "the plate draws when its parent maps");
                verify(plate.visible);
                compare(bubble.plateBounds, bounds, "mapping the window keeps its requested crop");
                host.visible = false;
                verify(renderedFrame(root));
                compare(bubble.plateBounds, bounds, "hiding the window keeps the card's geometry");
            } finally {
                plate.parent = bubble;
            }
        }

        function test_each_plate_holds_its_content_inside_its_padding_data() { return inBothModes(); }
        function test_each_plate_holds_its_content_inside_its_padding(data) {
            put(data);
            const shown = plates();
            const card = root.look.plate.card;
            const lines = bubble.textItems.filter(item => bubble.drawn(item) && item.height > 0);
            verify(lines.length >= 1, "the overlay draws its lines");
            // The body's lines (his words, an answer, the microphone's
            // silence, a fault's step) stand the box's inkShift low, so their
            // ink has even air over and under it (tst_jarvis_bubble.qml's
            // test_text_boxes_keep_even_air). A status line alone stands on
            // its capitals' centre, and a held request's column keeps its
            // form, its answers ending it: neither shifts.
            const statusLine = named("statusLine");
            const shifted = ["heard", "answer", "input", "action"].indexOf(bubble.card.body.kind) !== -1;
            for (const item of lines) {
                const words = item.shownHeight !== undefined;
                // The words draw their shown lines at the bottom of their item.
                const line = words ? item.mapToItem(root, 0, item.height - item.shownHeight, item.width, item.shownHeight) : painted(item);
                const shift = shifted && item !== statusLine ? named("overlayCard").inkShift : 0;
                const box = { x: line.x, y: line.y - shift, width: line.width, height: line.height };
                holds(shown.textCard, box, card.paddingX, card.paddingY, words ? "the words" : String(item.text).slice(0, 24));
            }
            for (const answer of all(bubble, []).filter(item => item.quiet !== undefined && item.form !== undefined && bubble.drawn(item)))
                holds(shown.textCard, answer.mapToItem(root, 0, 0, answer.width, answer.height), card.paddingX, card.paddingY, "the answer " + answer.text);
            if (bubble.pillShown)
                for (const icon of all(bubble, []).filter(item => item.entry !== undefined && item.visible))
                    holds(shown.iconPill, icon.mapToItem(root, 0, 0, icon.width, icon.height), root.look.plate.pill.padding, root.look.plate.pill.padding, "the icon " + icon.entry.intent);
            // No content stands on the rim.
            for (const name in shown) {
                const rim = shown[name].item.rim;
                const pad = name === "iconPill" ? root.look.plate.pill.padding : Math.min(card.paddingX, card.paddingY);
                verify(rim > 0 && pad >= rim, name + " pads its content past its rim of " + rim);
            }
            // Nothing stands behind the orb. The box the plates keep clear
            // holds every state's outermost strand, 1.095 of the state's
            // radius at rest (shaders/glass-bead.frag `rs`), at its
            // loudest.
            const drawn = orbBox();
            const canvas = orb().width;
            for (const name in root.look.state) {
                const strand = 1.095 * root.look.state[name].radius * (1 + root.look.state[name].driveRadius) * canvas / 2;
                verify(drawn.width / 2 >= strand, "the plates stand clear of the " + name + " orb: " + drawn.width / 2 + " against " + strand);
            }
        }

        // One style draws the same plates and inks whatever the theme's
        // mode: the style, not the mode, picks the material and the look's
        // overrides.
        function test_one_style_draws_the_same_in_both_modes_data() {
            const rows = [];
            for (const style of ["dark", "light"])
                for (const ground of ["#ffffff", "#000000", "#2068d0"])
                    rows.push({ tag: style + " " + ground, style: style, ground: ground });
            return rows;
        }
        function test_one_style_draws_the_same_in_both_modes(data) {
            Theme.appearanceInput = JSON.stringify({ glassStyle: data.style });
            ground.color = data.ground;
            const pose = poses()[1];
            const words = bubble.textItems.find(item => item.shownLines !== undefined);
            verify(words !== undefined, "the caption is built");
            const capture = state => {
                put(state);
                tryCompare(words, "settled", true);
                for (const name of pose.plates) {
                    const plate = named(name);
                    verify(plate !== undefined, name + " is built");
                    tryCompare(plate, "visible", true);
                    verify(plate.drawn, name + " draws glass");
                }
                // IconButton can still be settling an earlier colour
                // transition. Compare the pixels of the settled glyphs,
                // including the checked icon, over the matching glass.
                const buttons = all(bubble.plateLayer, []).filter(item => item.entry !== undefined && item.visible);
                verify(buttons.length > 0);
                for (const button of buttons)
                    tryCompare(button.contentItem, "color", Qt.color(button.checked ? root.look.icon.on : root.look.icon.rest));
                verify(renderedFrame(root), "the settled plates draw");
                return { image: grabImage(root), plates: plates() };
            };
            const dark = capture(pose);
            const values = JSON.stringify(root.look);
            const light = capture(Object.assign({}, pose, { light: true }));
            compare(JSON.stringify(root.look), values, "the mode selects no other material or ink value");
            for (const name of pose.plates) {
                const box = dark.plates[name].box;
                compare(light.plates[name].box, box, name + " keeps its box in both modes");
                // GlassSurface's shader extends one pixel past the box for antialiasing.
                const left = Math.floor(box.x) - 1, right = Math.ceil(box.x + box.width) + 1;
                const top = Math.floor(box.y) - 1, bottom = Math.ceil(box.y + box.height) + 1;
                verify(left >= 0 && top >= 0 && right <= dark.image.width && bottom <= dark.image.height,
                    name + " and its rim lie inside the captured frame");
                for (let y = top; y < bottom; y++) {
                    for (let x = left; x < right; x++) {
                        const before = dark.image.pixel(x, y), after = light.image.pixel(x, y);
                        if (!Qt.colorEqual(before, after))
                            compare(after, before, name + " keeps its pixels over " + data.ground + " at " + x + "," + y);
                    }
                }
            }
        }

        // The look judges its inks on the drawn glass's ground, in each
        // style.
        function test_the_look_judges_its_inks_on_the_drawn_ground_data() {
            return [{ tag: "dark", style: "dark" }, { tag: "light", style: "light" }, { tag: "clear", style: "clear" }];
        }
        function test_the_look_judges_its_inks_on_the_drawn_ground(data) {
            Theme.appearanceInput = JSON.stringify({ glassStyle: data.style });
            compare(String(Qt.color(root.look.glass.ground)), String(Qt.color(Theme.glass.glass.ground)), data.style + " hands its ground to the look");
            compare(String(Qt.color(root.look.glass.base)), String(Qt.color(Theme.glass.glass.base)), data.style + " hands its body to the look");
        }

        // What a line stands on is its plate's body: the style's fill over
        // the wallpaper, read over white and over black in each mode,
        // clear of the rim and the content, with the edge light hidden.
        // The same two readings give a pixel's alpha, which decides the
        // compositor's blur: the body's is the fill's, above the core
        // rule's threshold, 0.7 (shell/Core/HyprlandLayer.js).
        function test_the_body_takes_the_styles_fill_data() {
            const rows = [];
            for (const light of [false, true])
                for (const pose of [poses()[1], poses()[3]])
                    rows.push(Object.assign({}, pose, { tag: (light ? "light " : "dark ") + pose.tag, light: light }));
            return rows;
        }
        function test_the_body_takes_the_styles_fill(data) {
            put(data);
            const shown = plates();
            for (const name in shown) shown[name].item.edgeShown = false;
            const fill = Qt.color(Theme.glass.glass.fill);
            const over = wall => {
                ground.color = wall;
                verify(renderedFrame(root), "the plates draw over " + wall);
                return grabImage(root);
            };
            const white = over("#ffffff");
            const black = over("#000000");
            const alpha = (x, y) => 1 - (white.red(x, y) - black.red(x, y)) / 255;
            const reads = (name, image, wall, x, y) => {
                const got = [image.red(x, y), image.green(x, y), image.blue(x, y)];
                const want = [fill.r, fill.g, fill.b].map(channel => 255 * (channel * fill.a + wall * (1 - fill.a)));
                verify(got.every((channel, i) => Math.abs(channel - want[i]) <= 4), name + "'s body reads " + got + " at " + [x, y] + ", its fill over the wallpaper is " + want);
            };
            for (const name of data.plates) {
                verify(shown[name] !== undefined, name + " draws in this pose");
                const box = shown[name].box;
                const y = Math.round(box.y + box.height / 2);
                const inBody = box.x + (name === "iconPill" ? 6 : 8);
                reads(name, white, 1, inBody, y);
                reads(name, black, 0, inBody, y);
                const body = alpha(inBody, y);
                verify(Math.abs(body - fill.a) <= 0.02, name + "'s body draws at alpha " + body + ", the fill's is " + fill.a);
                verify(body > 0.7, name + "'s body at alpha " + body + " stays above the blur threshold");
            }
            for (const name in shown) shown[name].item.edgeShown = true;
        }

        // The wrap orb's frame with its clocks at CLOCKS.
        function frameAt(clocks) {
            const held = wrapOrb.data.find(item => item.reset !== undefined && item.flow !== undefined);
            for (const name in clocks) held[name] = clocks[name];
            verify(renderedFrame(wrapStage), "the wrap orb draws");
            return grabImage(wrapStage);
        }
        // The mean difference of two frames over every second pixel, in
        // 8-bit steps a channel.
        function difference(a, b) {
            let sum = 0;
            let count = 0;
            for (let y = 0; y < wrapOrb.height; y += 2)
                for (let x = 0; x < wrapOrb.width; x += 2) {
                    sum += Math.abs(a.red(x, y) - b.red(x, y)) + Math.abs(a.green(x, y) - b.green(x, y)) + Math.abs(a.blue(x, y) - b.blue(x, y));
                    count += 3;
                }
            return sum / count;
        }
        // Each clock's step between two frames: a little motion that every
        // style draws, under any wrap's jump.
        readonly property var steps: ({ time: 0.02, flow: 0.004, swirl: 0.004 })
        // Whether the frames across the clocks' wraps at TURNS differ no
        // more than the two frames before them, the same step apart: every
        // clock steps from three steps short of its turn to one short, and
        // then past its turn to one step after it.
        function crossing(turns) {
            const at = offset => {
                const clocks = {};
                for (const name in steps) clocks[name] = ((turns[name] + offset * steps[name]) % turns[name] + turns[name]) % turns[name];
                return frameAt(clocks);
            };
            const early = at(-3);
            const late = at(-1);
            const past = at(1);
            const before = difference(early, late);
            const across = difference(late, past);
            return { continuous: across <= 2 * before + 0.25, before: before, across: across };
        }
        // One row per option of the Orb style setting, the one list of
        // styles. A wrap's jump comes from the multiple of a clock a
        // shader reads, which no state changes; acting turns on every part
        // that reads a clock, its sparks' twinkle included.
        function test_each_style_moves_continuously_across_the_wraps_data() {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.jarvis/manifest.json"), false);
            request.send();
            return JSON.parse(request.responseText).schema.orbStyle.options.map(option => ({ tag: option.value, style: option.value }));
        }
        function test_each_style_moves_continuously_across_the_wraps(data) {
            verify(root.look.state.acting.sparks > 0, "acting twinkles");
            wrapStage.visible = true;
            try {
                wrapOrb.style = data.style;
                wrapOrb.phase = "acting";
                const read = crossing({ time: wrapOrb.twinkleTurn, flow: wrapOrb.flowTurn, swirl: wrapOrb.swirlTurn });
                verify(read.continuous, "the frames across the wraps differ by " + read.across + ", the frames before them by " + read.before);
            } finally {
                wrapStage.visible = false;
            }
        }

        // Each style draws its disc whole inside its edge: over white and
        // over black the core reads the same, so its alpha is 1 and no
        // window shows through, which over a half-light window would read
        // as two halves. The core read is the middle fifth of the canvas
        // across, inside every style's disc at the radius of any state.
        function test_each_style_draws_its_disc_whole_data() { return test_each_style_moves_continuously_across_the_wraps_data(); }
        function test_each_style_draws_its_disc_whole(data) {
            wrapStage.visible = true;
            try {
                wrapOrb.style = data.style;
                wrapOrb.phase = "idle";
                const over = wall => {
                    wrapGround.color = wall;
                    verify(renderedFrame(wrapStage), data.style + " draws over " + wall);
                    return grabImage(wrapStage);
                };
                const white = over("#ffffff");
                const black = over("#000000");
                const centre = wrapOrb.width / 2;
                const reach = wrapOrb.width / 10;
                let least = 1;
                let at = null;
                for (let y = Math.ceil(centre - reach); y <= centre + reach; y += 2)
                    for (let x = Math.ceil(centre - reach); x <= centre + reach; x += 2) {
                        if ((x - centre) * (x - centre) + (y - centre) * (y - centre) > reach * reach) continue;
                        const alpha = 1 - Math.max(white.red(x, y) - black.red(x, y), white.green(x, y) - black.green(x, y), white.blue(x, y) - black.blue(x, y)) / 255;
                        if (alpha < least) { least = alpha; at = [x, y]; }
                    }
                verify(least >= 1 - 1 / 255, data.style + "'s disc lets the window through at " + at + ": alpha " + least);
            } finally {
                wrapGround.color = "#808080";
                wrapStage.visible = false;
            }
        }

        // The planted control: Blades read across a swirl wrap at one turn,
        // where its petals, its flare and its rim light, turning at shares
        // of the swirl, jump.
        function test_a_wrap_where_the_motion_jumps_is_refused() {
            wrapStage.visible = true;
            try {
                wrapOrb.style = "blades";
                wrapOrb.phase = "thinking";
                const read = crossing({ time: wrapOrb.twinkleTurn, flow: wrapOrb.flowTurn, swirl: 2 * Math.PI });
                verify(!read.continuous, "the jump reads as one: the frames across the wraps differ by " + read.across + ", the frames before them by " + read.before);
            } finally {
                wrapStage.visible = false;
            }
        }

        // The card is as tall as the words' lines shown with its status line,
        // and one fixed width, whatever the words.
        function test_the_words_card_follows_the_lines_shown_data() {
            return [{ tag: "one line", caption: "Done.", lines: 1 }, { tag: "three lines", caption: caption, lines: 3 }];
        }
        function test_the_words_card_follows_the_lines_shown(data) {
            put(Object.assign({}, poses()[0], { caption: data.caption }));
            const words = bubble.textItems.find(item => item.shownHeight !== undefined);
            tryCompare(words, "shownLines", data.lines);
            const card = plates().textCard.item;
            const pad = root.look.plate.card;
            const status = named("statusRow");
            tryCompare(card, "height", data.lines * words.lineBox + 2 * pad.paddingY + status.height + root.look.layout.gap);
            // The words' lines stand the box's even-air shift low in their
            // slot (tst_jarvis_bubble.qml's test_text_boxes_keep_even_air).
            compare(words.y + words.height - named("overlayCard").inkShift, status.y - root.look.layout.gap,
                "the newest line stands next to the status line");
            compare(card.width, words.width + 2 * pad.paddingX);
        }

        // With the Glass page's Jarvis row off each plate draws the look's
        // own solid, not the theme's surface: its base opaque inside its
        // border.
        function test_without_glass_each_plate_draws_the_looks_own_solid() {
            put(poses()[1]);
            Theme.appearanceInput = JSON.stringify({ glassSurfaces: { jarvis: "off" } });
            const shown = plates();
            for (const name in shown) {
                const plate = shown[name].item;
                const values = root.look.plate.card;
                verify(!plate.on, name + " draws no glass");
                compare(holderOf(plate).active, false, name + " builds no glass pass");
                compare(String(bodyOf(plate).color), String(Qt.color(values.base)), name + " draws its base opaque");
                compare(String(edgeOf(plate).border.color), String(Qt.color(values.border)), name + " draws its border");
            }
            verify(bodyOf(shown.iconPill.item).radius >= shown.iconPill.item.width / 2, "the capsule stays round");
        }
    }
}
