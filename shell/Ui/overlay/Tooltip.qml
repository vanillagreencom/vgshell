import QtQuick
import QtQuick.Window
import QtQuick.Templates as T
import Quickshell
import qs.Commons
import qs.Ui

// A tooltip for `anchorItem`, the item it is declared in unless set, as a
// control's helper sets it on the control: it draws one title line and
// optional detail lines. A detail is a string line, `{ label, value }`
// for a count row whose value column aligns with the other count rows, or
// `{ secondary }` for a smaller, quieter line below the readings.
// After the theme's delay with the pointer resting on the item or
// after keyboard focus reaches it, the tooltip opens in its own surface
// on the item's `side`, "below" (the default), "right", or "clear", beside the item where it
// covers no text, image, Tab stop or notice or card plate of its window
// (`placed`), and takes no focus. Its window takes its place and size
// before it first shows. One tooltip shows at a time (OverlayState
// `tooltip`): one that opens closes the one that shows, except that a
// tooltip the focus alone opens does not close one the pointer rests on.
// It closes when the pointer leaves and focus leaves, on a press on
// the item, when the item hides or scrolls out of view, and it does
// not open while another overlay is open. Closed by a scroll or by
// another tooltip, it opens again when the pointer or the focus comes to
// rest on the item again, or, while it waits for the pointer's tooltip
// to close, once that one closes; closed by Escape or a link it opens
// again only after the pointer and the focus have both left the item.
// After a press it stays closed until the pointer or keyboard focus
// comes to fresh rest, so it never covers what the press opened.
// It opens beside `box`, a rectangle in the item's coordinates,
// the item's own box unless set, and wraps its text past `maxWidth`,
// `tooltip.maxWidth` unless set. A title or a plain detail line that holds a
// page or file reference (PageReference.js) draws the reference's words
// alone. With `pageLinks` set, such a line whose reference names a page
// or a file draws as a link (LinkText), and a click on it, or Enter,
// Return or Space on it, emits `pageActivated` with that page and tab, a
// file reference's being `file:<path>` and "", and closes the tooltip;
// the owner opens it through the core's reference route.
// The pointer reaches a link across the gap: when it leaves the item, a
// tooltip with a link stays for `tooltip.delay`, stays while the pointer
// is on it, and closes that long after the pointer left it too. The
// tooltip never takes the keyboard. The item hands each key it gets to
// `takeKey` first, which answers whether the tooltip took it: Tab moves
// to the next link and draws its focus ring, and past the last one goes
// on to the next item; Shift+Tab moves back; Escape closes the tooltip.
// A tooltip with no link takes no key. Under a last line that
// is a link, the tooltip is as much taller as keeps that link's ring
// `focusRing.offset` clear of its border. The declaring item is an
// invisible, sizeless member of its parent. Its hover and press handlers
// are made on the anchor once, when it completes, so a later anchor is
// not followed.
Item {
    id: root

    property string text: ""
    property var details: []
    property bool barTitle: false
    // Draw a page reference as a link; the owner opens the page.
    property bool pageLinks: false
    signal pageActivated(string page, string tab)
    // An item with a label under it opens its tooltip to the right, so the
    // tooltip never covers that label.
    property string side: "below"
    property rect box: Qt.rect(0, 0, anchorItem === null ? 0 : anchorItem.width, anchorItem === null ? 0 : anchorItem.height)
    // The frame the user sees round the item when the item draws none of
    // its own, as a message box's FieldFrame round its frameless text
    // area; a "clear" tooltip opens beside it. Null: the item's own box.
    property Item frame: null
    property real maxWidth: Theme.tooltip.maxWidth
    readonly property int edge: edgeFor(side)
    // A corner of the box with the gravity of the opposite corner starts
    // the popup on that corner; only opposing edges are refused.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/PopupAnchor/
    readonly property int anchorEdges: edge
    readonly property int anchorGravity: side === "clear" ? Edges.Bottom | Edges.Right : edge
    // What a "clear" tooltip's window draws, read once as it opens
    // (`survey`), so no binding reads the item tree; null while closed.
    property var scene: null
    // The box a "clear" tooltip takes, in the item's coordinates; it moves
    // with the item, and the window is read again only at the next open.
    // The popup computes it from its own size (`placedBox`), so the box is
    // known when the popup first shows.
    readonly property rect placed: popup.item !== null ? popup.item.placedBox : Qt.rect(0, 0, 0, 0)
    // A "clear" tooltip is no wider than the box its window's content spans.
    readonly property real clearWidth: scene === null ? Infinity : scene.content.width
    property bool shown: false
    // Whether Escape or a link closed the tooltip while the item still
    // holds the pointer or the focus: it then waits for both to leave.
    property bool dismissed: false
    // Whether the tooltip waits for another tooltip to close before it
    // opens again (OverlayState `tooltip`).
    property bool waiting: false
    readonly property bool opened: popup.item !== null && popup.item.visible
    readonly property var tracker: popup.item === null ? null : popup.item.tracker
    property Item anchorItem: parent

    // The handlers live on the anchor, made once it is known: a handler
    // declared with a parent binding crashes the engine while the parent
    // is still null.
    property HoverHandler hover: null
    property TapHandler press: null
    // A press on the item since the pointer last entered it.
    property bool pressedHere: false
    property bool reasonTip: false
    property bool heldReason: false
    function showReason() {
        if (!live || OverlayState.open !== 0) return;
        dismissed = false;
        heldReason = true;
        if (!shown) {
            scene = survey();
            shown = true;
        }
    }
    readonly property Component hoverComponent: Component {
        HoverHandler {
            onHoveredChanged: if (!hovered) {
                root.pressedHere = false;
                root.heldReason = false;
            }
        }
    }
    // The default gesture policy grabs passively, so a finger's press goes on
    // to the anchor; any other one takes the touch from it. The handler lets
    // go past the drag threshold, and `pressedHere` holds the press after it.
    // https://doc.qt.io/qt-6/qml-qtquick-taphandler.html#gesturePolicy-prop
    // pointer-cursor-exempt: it watches a press on the anchor to close the tooltip; the anchor's own control owns the cursor
    // keyboard-path: the anchor's focus opens the tooltip and focus leaving closes it
    readonly property Component pressComponent: Component { TapHandler { onPressedChanged: if (pressed) root.pressAnchor(true) } }
    // A press also ends a keyboard rest even if the control keeps focus.
    readonly property bool anchorPressed: anchorItem instanceof T.AbstractButton && anchorItem.pressed
    property bool pressedWithFocus: false
    readonly property bool keyboardFocus: indicator.shown
    readonly property bool anchorFocused: anchorItem !== null && anchorItem.activeFocus
    onAnchorFocusedChanged: if (!anchorFocused) heldReason = false
    readonly property bool focusResting: keyboardFocus && !pressedWithFocus
    readonly property bool live: anchorItem !== null && anchorItem.visible && anchorItem.enabled && text !== ""
    readonly property bool unpressed: !(press !== null && press.pressed) && !pressedHere
    readonly property bool pointerResting: hover !== null && hover.hovered && unpressed
    readonly property bool resting: live && (pointerResting || focusResting || heldReason)

    // The lines that draw as links, the title as 0 and detail i as i + 1,
    // in the order Tab takes them.
    readonly property var links: [text].concat(Array.isArray(details) ? details : []).map((line, at) => linked(line) ? at : -1).filter(at => at !== -1)
    // The place in `links` of the link the keyboard is on, -1 for none.
    property int current: -1
    readonly property int currentLine: current >= 0 && current < links.length ? links[current] : -1
    // The line and the target of the link the keyboard is on, by which a
    // refresh of the lines finds that link again.
    property var held: null
    // The pointer may cross to a link and rest on it.
    readonly property bool reachable: live && unpressed && links.length > 0
    readonly property bool reached: reachable && popup.item !== null && popup.item.pointerOver
    // The pointer on the item or the popup, as `settle` last read it.
    property bool pointerWasOn: false

    visible: false

    FocusRing.Indicator {
        id: indicator
        item: root.anchorItem
    }

    // A line that draws as a link, in the place and the look of the Label
    // that draws it as words. `current` draws its focus ring.
    component LinkLine: Loader {
        id: slot

        property string line: ""
        property string role: "body"
        property string inkRole: role
        property color tint
        property int wrapMode: Text.Wrap
        property bool current: false
        // How far the link's ring reaches under this line.
        readonly property real ringBelow: item !== null ? item.ringBelow : 0
        // The height of the line as drawn, wrapped included: a Loader given
        // only a width keeps the height its item had before that width
        // wrapped it (Qt 6.12, tst_tooltip's wrapped link line), so a row
        // sized by the Loader drew its next line over the wrapped one.
        readonly property real lineHeight: item !== null ? item.height : 0
        signal pageActivated(string page, string tab)

        width: parent.width
        sourceComponent: LinkText {
            objectName: "tooltipLink"
            text: slot.line
            role: slot.role
            inkRole: slot.inkRole
            color: slot.tint
            wrapMode: slot.wrapMode
            focusPreview: slot.current
            onPageActivated: (page, tab) => slot.pageActivated(page, tab)
        }
    }

    function linked(line) {
        return pageLinks && typeof line === "string" && PageReference.parse(line).page !== "";
    }

    function lineAt(at) { return at === 0 ? text : details[at - 1]; }

    function linkAt(at) {
        const reference = PageReference.parse(lineAt(at));
        return { line: at, page: reference.page, tab: reference.tab };
    }

    // The place in `links` of the held link: its own line while that line
    // still links its target, else the first line that does, as when a
    // line above it came or went; -1 once no line links it.
    function heldPlace() {
        if (held === null) return -1;
        const holds = at => {
            const link = linkAt(at);
            return link.page === held.page && link.tab === held.tab;
        };
        const place = links.indexOf(held.line);
        return place !== -1 && holds(held.line) ? place : links.findIndex(holds);
    }

    // Start the grace when the pointer leaves the item or the popup, end it
    // when the pointer is on either, and close once nothing holds the
    // tooltip open. Several bindings change on one pointer move, in no
    // fixed order, so every one of them settles here from the state it
    // finds.
    function settle() {
        const pointerOn = pointerResting || reached;
        if (pointerOn || !reachable) grace.stop();
        else if (pointerWasOn && shown) grace.restart();
        pointerWasOn = pointerOn;
        if (!resting && !reached && !grace.running) shown = false;
    }

    function pressAnchor(pointer) {
        if (reasonTip) {
            showReason();
            return;
        }
        if (pointer) pressedHere = true;
        if (keyboardFocus) pressedWithFocus = true;
        shown = false;
    }

    function activate(page, tab) {
        dismissed = true;
        pageActivated(page, tab);
        closing.restart();
    }

    // Whether the tooltip took the key the item got.
    function takeKey(event) {
        if (!shown || (links.length === 0 && !reasonTip)) return false;
        if (event.key === Qt.Key_Escape) {
            heldReason = false;
            dismissed = true;
            shown = false;
            return true;
        }
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return false;
        if (event.key === Qt.Key_Tab) {
            current = current + 1 < links.length ? current + 1 : -1;
            return current !== -1;
        }
        if (event.key === Qt.Key_Backtab) {
            if (current === -1) return false;
            current -= 1;
            return true;
        }
        if (currentLine !== -1 && [Qt.Key_Return, Qt.Key_Enter, Qt.Key_Space].indexOf(event.key) !== -1) {
            const reference = PageReference.parse(lineAt(currentLine));
            activate(reference.page, reference.tab);
            return true;
        }
        return false;
    }

    function edgeFor(name) {
        if (name === "below") return Edges.Bottom;
        if (name === "right") return Edges.Right;
        if (name === "clear") return Edges.Top | Edges.Left;
        throw new Error("Tooltip: side=" + JSON.stringify(name) + " unexpected");
    }

    function cut(a, b) {
        const x = Math.max(a.x, b.x), y = Math.max(a.y, b.y);
        const width = Math.min(a.x + a.width, b.x + b.width) - x;
        const height = Math.min(a.y + a.height, b.y + b.height) - y;
        return width > 0 && height > 0 ? { x: x, y: y, width: width, height: height } : null;
    }

    function covered(a, b) {
        const both = cut(a, b);
        return both === null ? 0 : both.width * both.height;
    }

    // What a drawn item is to a "clear" tooltip: a Tab stop is a
    // "control", a Text, TextInput or TextEdit a "text" ("repeat" when
    // it declares repeatsReason), an Image or an
    // Icon of this module an "image", and a notice or a card that
    // declares `plate` (Callout, Card) a "plate", whose content is read
    // too; anything else, another Shape or a background, draws no
    // obstacle of its own. A Qt Quick
    // Controls control sets activeFocusOnTab from its focusPolicy.
    // A pointer-only button still needs its full box kept clear, as a
    // list Switch with Qt.NoFocus does (tst_reasontip.qml).
    // https://doc.qt.io/qt-6/qml-qtquick-controls-abstractbutton.html
    function obstacleKind(item) {
        if (item.activeFocusOnTab === true || item instanceof T.AbstractButton) return "control";
        if (typeof item.text === "string" && item.contentWidth !== undefined && item.font !== undefined) return item.repeatsReason === true ? "repeat" : "text";
        if (item.sourceSize !== undefined) return "image";
        if (Array.isArray(item.painted) && item.stroke !== undefined) return "image";
        if (item.plate === true) return "plate";
        return "";
    }

    // The box `item` draws in `view`'s coordinates: a text's words where
    // its alignment puts them, since the room after them is free, an
    // Icon's ink (`painted`, [left, top, right, bottom]), else the item's
    // box.
    function drawnBox(item, kind, view) {
        if (kind === "image" && Array.isArray(item.painted)) {
            const ink = item.painted;
            return item.mapToItem(view, ink[0], ink[1], ink[2] - ink[0], ink[3] - ink[1]);
        }
        if (kind !== "text" && kind !== "repeat") return item.mapToItem(view, 0, 0, item.width, item.height);
        const roomX = item.width - item.leftPadding - item.rightPadding;
        const roomY = item.height - item.topPadding - item.bottomPadding;
        const across = item.effectiveHorizontalAlignment;
        const along = item.verticalAlignment;
        const x = item.leftPadding + (across === Text.AlignRight ? roomX - item.contentWidth : across === Text.AlignHCenter ? (roomX - item.contentWidth) / 2 : 0);
        const y = item.topPadding + (along === Text.AlignBottom ? roomY - item.contentHeight : along === Text.AlignVCenter ? (roomY - item.contentHeight) / 2 : 0);
        return item.mapToItem(view, x, y, item.contentWidth, item.contentHeight);
    }

    // What the item's window draws, in its content item's coordinates:
    // `obstacles`, { x, y, width, height, control, plate } for each drawn
    // text, image, Tab stop and plate, cut by every clipping item that
    // holds it; `anchor`, the box the places keep clear of: the `frame`
    // where one is set, else the item's `box` and, for an item that lies
    // in a control as an unlock mark lies in its toggle, the nearest such
    // control, which the tooltip explains too; `itemBox`, that box beside
    // a set frame, else null;
    // `origin`, the item's own corner; and `content`, the box the
    // obstacles and that anchor span inside the window, on whole pixels. The item and all it holds, an unlock mark
    // too, are no obstacle, and an item that holds the item, a Tab stop
    // or a plate too, is read into. It surveys before the popup is built, then finds
    // the covered repeat text when the popup opens at its final size.
    function survey(place) {
        const view = anchorItem.Window.contentItem;
        if (view === null) throw new Error("Tooltip: anchor=" + anchorItem + " has no window to place a clear tooltip in");
        const holders = [];
        for (let at = anchorItem.parent; at !== null; at = at.parent) holders.push(at);
        const obstacles = [], repeats = [];
        let coveredRepeat = null;
        const walk = (item, held) => {
            if (item === anchorItem || !item.visible || item.opacity <= 0) return;
            const kind = holders.indexOf(item) === -1 ? obstacleKind(item) : "";
            if (kind !== "" && kind !== "plate") {
                const drawn = cut(drawnBox(item, kind, view), held);
                if (kind === "repeat" && drawn !== null && place !== undefined && covered(place, drawn) > 0) coveredRepeat = item;
                if (drawn !== null) (kind === "repeat" ? repeats : obstacles).push({ x: drawn.x, y: drawn.y, width: drawn.width, height: drawn.height, control: kind === "control", plate: false });
                return;
            }
            if (kind === "plate") {
                const drawn = cut(drawnBox(item, kind, view), held);
                if (drawn !== null) obstacles.push({ x: drawn.x, y: drawn.y, width: drawn.width, height: drawn.height, control: false, plate: true });
            }
            const inner = item.clip ? cut(item.mapToItem(view, 0, 0, item.width, item.height), held) : held;
            if (inner === null) return;
            for (const child of item.children) walk(child, inner);
        };
        const whole = { x: 0, y: 0, width: view.width, height: view.height };
        walk(view, whole);
        const mapped = anchorItem.mapToItem(view, box.x, box.y, box.width, box.height);
        const owner = holders.find(item => item.activeFocusOnTab === true);
        const owned = owner === undefined ? mapped : owner.mapToItem(view, 0, 0, owner.width, owner.height);
        const control = {
            x: Math.min(mapped.x, owned.x), y: Math.min(mapped.y, owned.y),
            width: Math.max(mapped.x + mapped.width, owned.x + owned.width) - Math.min(mapped.x, owned.x),
            height: Math.max(mapped.y + mapped.height, owned.y + owned.height) - Math.min(mapped.y, owned.y)
        };
        const framed = frame === null || !frame.visible ? null : cut(frame.mapToItem(view, 0, 0, frame.width, frame.height), whole);
        const anchor = framed === null ? control : framed;
        const span = obstacles.concat(repeats, [anchor]).reduce((all, each) => ({
            x: Math.min(all.x, each.x), y: Math.min(all.y, each.y),
            right: Math.max(all.right, each.x + each.width), bottom: Math.max(all.bottom, each.y + each.height)
        }), { x: Infinity, y: Infinity, right: -Infinity, bottom: -Infinity });
        const left = Math.ceil(Math.max(span.x, 0)), top = Math.ceil(Math.max(span.y, 0));
        const right = Math.floor(Math.min(span.right, whole.width)), bottom = Math.floor(Math.min(span.bottom, whole.height));
        const corner = anchorItem.mapToItem(view, 0, 0);
        return {
            obstacles: obstacles,
            repeats: repeats,
            covered: coveredRepeat,
            anchor: anchor,
            itemBox: framed === null ? null : control,
            origin: { x: corner.x, y: corner.y },
            content: { x: left, y: top, width: Math.max(0, right - left), height: Math.max(0, bottom - top) }
        };
    }

    // The places `width` by `height` beside the box `a`, `gap` from it,
    // below, above, right and left in that order, each centred on the box,
    // then on its start and on its end edge, held inside `room` along the
    // box's side; none overlaps the box.
    function besides(a, room, w, h, gap) {
        const hold = (at, low, size, span) => Math.max(low, Math.min(Math.round(at), low + span - size));
        const across = [a.x + (a.width - w) / 2, a.x, a.x + a.width - w].map(x => hold(x, room.x, w, room.width));
        const along = [a.y + (a.height - h) / 2, a.y, a.y + a.height - h].map(y => hold(y, room.y, h, room.height));
        const places = [];
        for (const y of [Math.ceil(a.y + a.height + gap), Math.floor(a.y - gap - h)])
            for (const x of across) places.push({ x: x, y: y, width: w, height: h });
        for (const x of [Math.ceil(a.x + a.width + gap), Math.floor(a.x - gap - w)])
            for (const y of along) places.push({ x: x, y: y, width: w, height: h });
        return places;
    }

    // What a place in `room` costs, compared in order: it leaves the room,
    // it covers a Tab stop, the plate area it covers, the area of text,
    // images and Tab stops it covers. A free place costs nothing.
    function cost(scene, place, room) {
        const on = kind => scene.obstacles.filter(kind).reduce((sum, each) => sum + covered(place, each), 0);
        return [
            covered(place, room) === place.width * place.height ? 0 : 1,
            scene.obstacles.some(each => each.control && covered(place, each) > 0) ? 1 : 0,
            on(each => each.plate),
            on(each => !each.plate)
        ];
    }

    // The box, in the window's content item coordinates, that a "clear"
    // tooltip `width` by `height` takes in `scene` (survey), in three
    // steps. First the places beside the anchor (`besides`) held inside
    // `content`, then each repeat text's rows, end and start aligned to
    // the anchor, then centred on the text: the first free one wins.
    // Else, beside a frame, the places beside the item inside the frame:
    // a message box's text stands over its own controls and leaves its
    // empty room beside them, while the frame fills its window's width
    // under a notice; the first free one wins. Else the place of the
    // first step that costs the least (`cost`).
    function clearPlace(scene, width, height, gap) {
        const a = scene.anchor, room = scene.content;
        const w = Math.ceil(width), h = Math.ceil(height);
        const hold = (at, low, size, span) => Math.max(low, Math.min(Math.round(at), low + span - size));
        const places = besides(a, room, w, h, gap);
        // On repeated text's rows, stay under the control before moving away.
        for (const repeat of scene.repeats) {
            const xs = [places[2].x, places[1].x, hold(repeat.x + (repeat.width - w) / 2, room.x, w, room.width)];
            for (const x of xs) {
                const place = { x: x, y: hold(repeat.y + (repeat.height - h) / 2, room.y, h, room.height), width: w, height: h };
                if (covered(place, a) === 0) places.push(place);
            }
        }
        const first = (one, other) => {
            for (let i = 0; i < one.length; i++) if (one[i] !== other[i]) return one[i] < other[i];
            return false;
        };
        const free = rank => rank.every(each => each === 0);
        let best = places[0], bestRank = cost(scene, best, room);
        for (const place of places.slice(1)) {
            const placeRank = cost(scene, place, room);
            if (first(placeRank, bestRank)) { best = place; bestRank = placeRank; }
        }
        if (free(bestRank)) return best;
        const inside = scene.itemBox === null ? undefined : besides(scene.itemBox, a, w, h, gap).find(place => free(cost(scene, place, a)));
        return inside === undefined ? best : inside;
    }

    // The place `clearPlace` picks, in the item's coordinates.
    function placedOn(scene, width, height) {
        const box = clearPlace(scene, width, height, Theme.tooltip.gap);
        return Qt.rect(box.x - scene.origin.x, box.y - scene.origin.y, box.width, box.height);
    }

    Component.onCompleted: {
        if (anchorItem === null) return;
        hover = hoverComponent.createObject(anchorItem);
        press = pressComponent.createObject(anchorItem);
    }

    // The delay starts as the pointer or the focus comes to rest on the
    // item, also while the other already rests there, so a tooltip a
    // scroll or another tooltip closed opens again on the next rest; one
    // Escape or a link closed does not (`dismissed`).
    function arm() {
        if (dismissed) return;
        if (resting && !shown) delay.restart();
    }
    onRestingChanged: {
        dismissed = false;
        if (resting) delay.restart();
        else {
            delay.stop();
            waiting = false;
        }
        // If an override clears the cue, let a selected link finish
        // handling the key before the tooltip settles.
        if (!resting && currentLine !== -1 && anchorItem !== null && anchorItem.activeFocus)
            Qt.callLater(root.settle);
        else
            settle();
    }
    onPointerRestingChanged: {
        if (pointerResting) arm();
        settle();
    }
    onFocusRestingChanged: if (focusResting) arm()
    onKeyboardFocusChanged: if (!keyboardFocus) pressedWithFocus = false
    onAnchorPressedChanged: if (anchorPressed) pressAnchor(hover !== null && hover.hovered)
    onReachableChanged: settle()
    onReachedChanged: settle()
    onShownChanged: {
        if (shown) {
            waiting = false;
            OverlayState.tooltip = root;
            return;
        }
        heldReason = false;
        current = -1;
        scene = null;
        if (OverlayState.tooltip === root) OverlayState.tooltip = null;
    }
    function publishCoverage() {
        if (side !== "clear") return;
        OverlayState.coveredReason = opened && scene !== null ? survey({ x: placed.x + scene.origin.x, y: placed.y + scene.origin.y, width: placed.width, height: placed.height }).covered : null;
    }
    onOpenedChanged: publishCoverage()
    onPlacedChanged: if (opened) publishCoverage()
    onCurrentChanged: held = current === -1 ? null : linkAt(links[current])
    // Every assign of the text or the details makes new `links`, the same
    // lines included, so the current link is kept by what it holds.
    onLinksChanged: current = heldPlace()

    Timer {
        id: delay
        interval: Theme.tooltip.delay
        // The window is read before the popup is built, so the popup is
        // built at the width that content box allows. A tooltip the focus
        // alone opens waits while another one shows under the pointer.
        onTriggered: {
            if (!(root.resting && OverlayState.open === 0)) return;
            const other = OverlayState.tooltip;
            if (other !== null && other !== root && other.pointerResting && !root.pointerResting) {
                root.waiting = true;
                return;
            }
            if (root.side === "clear") root.scene = root.survey();
            root.shown = true;
        }
    }

    // How long the pointer may take from the item to a link and back.
    Timer {
        id: grace
        interval: Theme.tooltip.delay
        onTriggered: root.settle()
    }

    // An activation closes the tooltip once its handler has returned: a
    // click's handler runs inside the popup the close destroys.
    Timer {
        id: closing
        interval: 0
        onTriggered: root.shown = false
    }

    Connections {
        target: OverlayState
        function onOpenChanged() { if (OverlayState.open > 0) root.shown = false; }
        // One tooltip shows at a time: another one's opening closes this
        // one, which then waits to open again while its item still holds
        // the pointer or the focus, until the other one closes.
        function onTooltipChanged() {
            const other = OverlayState.tooltip;
            if (other !== null && other !== root && root.shown) {
                root.shown = false;
                root.waiting = root.resting;
            } else if (other === null && root.waiting) {
                root.waiting = false;
                root.arm();
            }
        }
    }

    // LazyLoader owns its item and destroys it when active drops. A
    // tooltip has no window or content tree until its delay has elapsed.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/LazyLoader/
    LazyLoader {
        id: popup
        active: root.shown

        PopupWindow {
            id: window

            // A "clear" tooltip's place, from the window's own size: the
            // window exists before LazyLoader hands it out as its item
            // (lazyloader.cpp onIncubationCompleted,
            // Quickshell 0.3.1), so a place read through
            // that item would show the first frame at the item's corner.
            readonly property rect placedBox: root.side === "clear" && root.scene !== null ? root.placedOn(root.scene, implicitWidth, implicitHeight) : Qt.rect(0, 0, 0, 0)
            readonly property rect anchorRect: root.side === "clear" ? placedBox : root.box
            anchor.item: root.anchorItem
            anchor.rect.x: anchorRect.x
            anchor.rect.y: anchorRect.y
            anchor.rect.width: anchorRect.width
            anchor.rect.height: anchorRect.height
            // A negative margin grows the anchor rect past that edge, so the
            // popup opens the gap away from the item.
            anchor.edges: root.anchorEdges
            anchor.gravity: root.anchorGravity
            anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
            anchor.margins.bottom: root.edge === Edges.Bottom ? -Theme.tooltip.gap : 0
            anchor.margins.right: root.edge === Edges.Right ? -Theme.tooltip.gap : 0
            // No grab: Quickshell makes this a Qt ToolTip, which an outside
            // click leaves open; grabFocus true is a Popup with an xdg_popup
            // grab the compositor dismisses on a click outside.
            grabFocus: false
            // A plain tooltip must not intercept the move onto content
            // beneath it. Only a tooltip with a link needs pointer input.
            // An empty Region passes input through; null masks do not.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
            mask: root.reachable ? null : passiveMask
            readonly property Region passiveMask: Region {}
            // Its paddings take the content's ink at the inset's first
            // settle and its corner inset through Qt.callLater
            // (ClearingInset.settle), so a window shown before then shows
            // at a size and a place it leaves a turn later.
            visible: root.shown && sideInset.settledOnce
            // The tooltip closes itself, so its window keeps `visible`
            // bound to `shown` and opens again on the next rest.
            readonly property AnchorTracker tracker: AnchorTracker {
                popup: window
                anchor: root.anchorItem
                closeOnHide: false
                onAnchorHidden: root.shown = false
            }
            readonly property bool pointerOver: over.hovered
            color: "transparent"
            // One line up to `maxWidth`, then title and plain details
            // wrap; never wider than the output less its gutters, nor,
            // when "clear", than its window's content.
            readonly property real paddedWidth: Math.min(content.implicitWidth + 2 * Theme.tooltip.padding, OverlayState.widthFor(root.anchorItem, Math.min(root.maxWidth + 2 * Theme.tooltip.padding, root.clearWidth)))
            // The room under the content: the padding, or what the last
            // line's link ring needs to stand clear of the border.
            readonly property real paddingBelow: Math.max(sideInset.bottomPadding, content.ringBelow + Theme.focusRing.offset + Theme.surface.border)
            implicitWidth: Math.max(1, paddedWidth)
            implicitHeight: Math.max(1, content.implicitHeight + sideInset.topPadding + paddingBelow)

            // Under a rounded theme the text sits in from the sides until it
            // clears the drawn corner.
            ClearingInset {
                id: sideInset
                pad: Theme.tooltip.padding
                radius: Theme.tooltip.radius
                width: window.paddedWidth
                height: window.implicitHeight
                top: Theme.tooltip.padding
                content: content
            }

            // Solid while glass is on: its text is judged on that fill
            // (ThemeLogic.readabilityShortfalls), which reads over any
            // backdrop, where translucent glass over a light one would not.
            GlassSurface {
                objectName: "tooltipSurface"
                anchors.fill: parent
                surface: "tooltips"
                standard: Theme.tooltip
                solidOnly: true
            }

            // The whole popup, its padding too, holds a tooltip with a
            // link open under the pointer.
            HoverHandler { id: over }

            Item {
                id: content
                // Quickshell's proxywindow.cpp parents this item into its
                // QQuickWindow before showing it, but defers the empty mask
                // to expose, after the first buffer commit (VGS-2522).
                // Qt's Window.window exposes that backer; this flag makes
                // its first input region empty too. Later mask polish agrees.
                // Remove when Quickshell applies masks before showing.
                // https://doc.qt.io/qt-6/qml-qtquick-window.html#window-attached-prop
                // https://doc.qt.io/qt-6/qt.html#WindowType-enum
                Window.onWindowChanged: {
                    const backer = Window.window;
                    if (backer !== null && !root.reachable)
                        backer.flags |= Qt.WindowTransparentForInput;
                }
                objectName: "tooltipContent"
                x: sideInset.inset
                y: sideInset.topPadding
                width: Math.max(0, window.width - 2 * sideInset.inset)
                height: column.implicitHeight
                implicitWidth: Math.min(Math.max(titleWidth, detailWidth), root.maxWidth)
                implicitHeight: column.implicitHeight

                readonly property real titleWidth: Math.min(Math.ceil(titleLink.active ? titleLink.implicitWidth : titleLabel.implicitWidth), root.maxWidth)
                readonly property real labelColumnWidth: detailColumn.maxColumn("labelImplicitWidth")
                readonly property real valueColumnWidth: detailColumn.maxColumn("valueImplicitWidth")
                readonly property real countWidth: labelColumnWidth > 0 || valueColumnWidth > 0 ? labelColumnWidth + Theme.tooltip.gap + valueColumnWidth : 0
                readonly property real detailWidth: Math.min(Math.max(detailColumn.maxColumn("detailWidth"), countWidth), root.maxWidth)
                readonly property string detailRole: "itemHint"
                // The tooltip's own ink, which reads on the fill its
                // glass draws (Tokens.js tooltip.detail).
                readonly property color detailColor: Theme.tooltip.detail
                readonly property real ringBelow: detailColumn.visible ? detailColumn.lastRingBelow() : titleLink.ringBelow
                readonly property int lineWrapMode: Text.Wrap

                function detailModel() {
                    if (Array.isArray(root.details)) return root.details;
                    throw new Error("Tooltip: details=" + JSON.stringify(root.details) + " unexpected");
                }

                function isCount(entry) {
                    return entry !== null && typeof entry === "object" && !Array.isArray(entry)
                        && Object.prototype.hasOwnProperty.call(entry, "label")
                        && Object.prototype.hasOwnProperty.call(entry, "value");
                }

                function detailKind(entry, index) {
                    if (typeof entry === "string") return "plain";
                    if (isCount(entry)) return "count";
                    if (entry !== null && typeof entry === "object" && typeof entry.secondary === "string") return "secondary";
                    throw new Error("Tooltip: details[" + index + "]=" + JSON.stringify(entry) + " unexpected");
                }

                function detailHidden(entry) {
                    return isCount(entry) && (entry.value === 0 || entry.value === "0");
                }

                Column {
                    id: column
                    width: content.width
                    spacing: Theme.tooltip.gap

                    Item {
                        width: parent.width
                        height: titleLink.active ? titleLink.lineHeight : titleLabel.height

                        Label {
                            id: titleLabel
                            objectName: "tooltipTitle"
                            visible: !titleLink.active
                            role: "tooltip"
                            inkRole: root.barTitle ? "bodyStrong" : role
                            text: PageReference.plain(root.text)
                            color: Theme.tooltip.foreground
                            width: parent.width
                            wrapMode: content.lineWrapMode
                        }

                        LinkLine {
                            id: titleLink
                            active: root.linked(root.text)
                            line: root.text
                            role: titleLabel.role
                            inkRole: titleLabel.inkRole
                            tint: titleLabel.color
                            wrapMode: content.lineWrapMode
                            current: root.currentLine === 0
                            onPageActivated: (page, tab) => root.activate(page, tab)
                        }
                    }

                    Column {
                        id: detailColumn
                        objectName: "tooltipDetails"
                        width: parent.width
                        spacing: Theme.tooltip.gap
                        visible: root.details.length > 0

                        function maxColumn(propertyName) {
                            var max = 0;
                            for (var i = 0; i < children.length; i++) {
                                var child = children[i];
                                if (child.visible && child[propertyName] !== undefined)
                                    max = Math.max(max, Math.ceil(child[propertyName]));
                            }
                            return max;
                        }

                        // The last drawn row's, 0 where it holds no link.
                        function lastRingBelow() {
                            for (var i = children.length - 1; i >= 0; i--)
                                if (children[i].visible && children[i].ringBelow !== undefined) return children[i].ringBelow;
                            return 0;
                        }

                        Repeater {
                            model: content.detailModel()
                            delegate: Item {
                                objectName: kind === "count" ? "tooltipCountRow" : "tooltipDetailRow"
                                property var entry: modelData
                                readonly property string kind: content.detailKind(entry, index)
                                readonly property bool secondary: kind === "secondary"
                                readonly property bool zeroRow: content.detailHidden(entry)
                                readonly property bool isCountDetail: kind === "count"
                                readonly property real ringBelow: plainLink.ringBelow
                                readonly property real labelImplicitWidth: countLabel.implicitWidth
                                readonly property real valueImplicitWidth: valueLabel.implicitWidth
                                readonly property real detailWidth: isCountDetail
                                    ? labelImplicitWidth + Theme.tooltip.gap + valueImplicitWidth
                                    : Math.min(Math.ceil(plainLink.active ? plainLink.implicitWidth : plainLabel.implicitWidth), root.maxWidth)
                                width: detailColumn.width
                                height: !visible ? 0 : isCountDetail ? Math.max(countLabel.height, valueLabel.height)
                                    : plainLink.active ? plainLink.lineHeight : plainLabel.y + plainLabel.height
                                visible: !zeroRow

                                Label {
                                    id: plainLabel
                                    objectName: secondary ? "tooltipSecondaryLine" : "tooltipDetailLine"
                                    visible: !isCountDetail && !plainLink.active
                                    role: secondary ? "menuItemHint" : content.detailRole
                                    color: content.detailColor
                                    text: isCountDetail ? "" : PageReference.plain(secondary ? entry.secondary : entry)
                                    y: secondary ? Theme.tooltip.gap : 0
                                    width: parent.width
                                    wrapMode: content.lineWrapMode
                                }

                                LinkLine {
                                    id: plainLink
                                    active: root.linked(entry)
                                    line: active ? entry : ""
                                    role: plainLabel.role
                                    tint: plainLabel.color
                                    wrapMode: content.lineWrapMode
                                    current: root.currentLine === index + 1
                                    onPageActivated: (page, tab) => root.activate(page, tab)
                                }

                                Label {
                                    id: countLabel
                                    objectName: "tooltipCountLabel"
                                    visible: kind === "count"
                                    role: content.detailRole
                                    color: Theme.tooltip.foreground
                                    text: kind === "count" ? String(entry.label) : ""
                                    width: Math.max(0, parent.width - content.valueColumnWidth - Theme.tooltip.gap)
                                    elide: Text.ElideRight
                                }

                                Label {
                                    id: valueLabel
                                    objectName: "tooltipCountValue"
                                    visible: kind === "count"
                                    role: content.detailRole
                                    color: Theme.tooltip.foreground
                                    text: kind === "count" ? String(entry.value) : ""
                                    x: parent.width - width
                                    width: content.valueColumnWidth
                                    horizontalAlignment: Text.AlignRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Connections {
        target: popup.item
        function onVisibleChanged() { if (popup.item !== null && !popup.item.visible) root.shown = false; }
    }

    Component.onDestruction: {
        if (hover !== null) hover.destroy();
        if (press !== null) press.destroy();
    }
}
