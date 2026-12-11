import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Ui
import "../foundation/KeyNavLogic.js" as KeyNavLogic

// A view the reader works in beside a window's main content, such as the
// Jarvis console's History: a panel the window's height that slides in
// from the window's left edge over a Scrim. It makes no window: it fills
// its parent and is declared after the content it covers, and a dialog
// its content opens is declared after it, so that dialog stands above it.
// Content goes in the default property, usually one Pane that fills it.
// It is `Theme.size.window.width` wide, and in a narrower parent it leaves
// `space.xxl` of the scrim beside it.
//
// `open` is the caller's. A press on the scrim and Escape inside the panel
// emit `dismissed`, and the caller sets `open` false. A press on the
// panel's blank room and the wheel there reach nothing under it. The
// caller sets `Accessible.name`.
//
// Opening, it records the control that held the focus and its focus
// reason, then hands the focus to `initialFocus`, or with none to its
// first focusable item, with no ring. While it is open, Tab on its last
// focusable item goes to the first and Backtab on the first goes to the
// last, so the keyboard never reaches the content under it; between them
// Qt's own order runs. Closing, it gives the focus back to that control
// with its reason, but only while the focus is inside the panel or on
// nothing: a caller that moved the focus out first keeps it there. With
// no such control left to take it, the focus leaves the panel for the
// focus scope around it. From the moment it starts closing, its content
// takes no focus, and it takes no press: a press during the close
// motion reaches what it covered.
//
// It opens and closes with the bar flyouts' fade and short slide
// (`motion.flyout`), at once at motion scale 0, and keeps drawing its
// content while it closes. `progress` reads how far it has come in: 0
// closed, 1 open.
FocusScope {
    id: root

    property bool open: false
    property Item initialFocus: null
    default property alias content: body.data
    readonly property real progress: inner.progress
    signal dismissed()

    anchors.fill: parent
    visible: inner.showing
    // The panel slides in from outside this box, and its ground reaches
    // past the window's edges (see `ground`); neither draws outside it.
    clip: true
    Accessible.role: Accessible.Dialog

    onOpenChanged: open ? show() : hide()
    Component.onCompleted: if (open) show()
    Component.onDestruction: motion.stop()

    QtObject {
        id: inner
        property real progress: 0
        property bool showing: false
        property Item opener: null
        property int openerReason: Qt.OtherFocusReason
    }

    function show() {
        const win = root.Window.window;
        const focused = win === null ? null : win.activeFocusItem;
        if (focused !== null && focused !== win.contentItem && !KeyNavLogic.contains(root, focused)) {
            inner.opener = focused;
            inner.openerReason = reasonOf(focused);
        }
        inner.showing = true;
        body.enabled = true;
        setMotion(1);
        takeFocus();
    }

    // With no item holding the focus, an active window reports its root
    // item, `contentItem`, as the active focus item: the root is a focus
    // scope that holds the focus (Qt 6 qquickwindow.cpp,
    // QQuickWindowPrivate::init; qtdeclarative's tst_qquickfocusscope
    // compares the two).
    function hide() {
        const win = root.Window.window;
        const focused = win === null ? null : win.activeFocusItem;
        const held = focused === null || focused === win.contentItem || KeyNavLogic.contains(root, focused);
        const opener = inner.opener;
        inner.opener = null;
        if (held && opener !== null && KeyNavLogic.shown(opener, null)) opener.forceActiveFocus(inner.openerReason);
        // Disabling an item hands its active focus to its focus scope, here
        // `root`, and a disabled item takes none (Qt 6.12 qquickitem.cpp,
        // QQuickItemPrivate::setEffectiveEnableRecur; qquickdeliveryagent.cpp,
        // setFocusInScope). Clearing a focus scope's own focus then passes
        // the active focus to the scope around it (clearFocusInScope), so
        // no key reaches the panel once it closes.
        body.enabled = false;
        if (root.focus) root.focus = false;
        setMotion(0);
    }

    // The focus reason of the control holding ITEM, a Qt Control being
    // the item that keeps one.
    function reasonOf(item) {
        for (let at = item; at !== null; at = at.parent) {
            if ("focusReason" in at) return at.focusReason;
        }
        return Qt.OtherFocusReason;
    }

    function takeFocus() {
        const named = initialFocus !== null && initialFocus.enabled && KeyNavLogic.shown(initialFocus, null);
        const target = named ? initialFocus : KeyNavLogic.focusables(body)[0];
        if (target !== undefined) KeyNavLogic.focusInitial(target, root.Window.window);
    }

    // Tab past the last focusable item wraps to the first, Backtab before
    // the first to the last; any other press leaves the key to Qt's order.
    function wrap(event, step) {
        const stops = KeyNavLogic.focusables(body);
        const focused = root.Window.activeFocusItem;
        let at = -1;
        for (let i = 0; i < stops.length; i++) {
            if (stops[i] === focused || KeyNavLogic.contains(stops[i], focused)) at = i;
        }
        const end = step > 0 ? stops.length - 1 : 0;
        if (stops.length === 0 || at !== end) {
            event.accepted = false;
            return;
        }
        stops[step > 0 ? 0 : stops.length - 1].forceActiveFocus(step > 0 ? Qt.TabFocusReason : Qt.BacktabFocusReason);
    }

    function setMotion(target) {
        motion.stop();
        if (Theme.motion.flyout.travel.duration <= 0) {
            inner.progress = target;
            if (target === 0) inner.showing = false;
            return;
        }
        motion.to = target;
        motion.duration = Theme.motion.flyout.travel.duration;
        motion.easing.type = Theme.motion.flyout.travel.easing;
        motion.start();
    }

    NumberAnimation {
        id: motion
        target: inner
        property: "progress"
        onStopped: if (!root.open && inner.progress === 0) inner.showing = false
    }

    Keys.onEscapePressed: event => { if (root.open) root.dismissed(); else event.accepted = false; }

    // Window.activeFocusItem is the key receiver; Keys handles its specific
    // signals before native Tab navigation (Qt 6 Window and Keys), as in
    // Dialog.qml. A keymap can report Shift+Tab as Tab with Shift held.
    Connections {
        target: {
            const focused = root.Window.activeFocusItem;
            return root.open && focused !== null && KeyNavLogic.contains(body, focused) ? focused.Keys : null;
        }
        function onTabPressed(event) { root.wrap(event, event.modifiers & Qt.ShiftModifier ? -1 : 1); }
        function onBacktabPressed(event) { root.wrap(event, -1); }
    }

    // A fade leaves an item taking input, and a disabled item takes no
    // press (Qt 6.12 Item.opacity and Item.enabled; qquickdeliveryagent.cpp,
    // QQuickDeliveryAgentPrivate::eventTargetsAppend skips one), so the
    // scrim takes presses only while the panel is open.
    Scrim {
        opacity: inner.progress
        enabled: root.open
        onClicked: root.dismissed()
    }

    Item {
        id: panel
        // The ground a shared key hint in the content reads on, which lies
        // beside the ground rather than inside it (HintGround.js).
        readonly property color hintGround: ground.hintGround

        width: Math.max(0, Math.min(root.width - Theme.space.xxl, Theme.size.window.width))
        height: root.height
        opacity: inner.progress
        // The panel fades as one image while it moves (PassivePopup.qml).
        layer.enabled: root.visible && inner.progress < 1
        transform: Translate { x: -Theme.motion.flyout.slide * (1 - inner.progress) }

        // The ground reaches one border width past the window's left, top
        // and bottom edges, which `root` clips, so its border shows only
        // as the one line at the inner edge. `solidOnly`: the panel always
        // lies over its own window's content, which GlassSurface.overContent
        // cannot see from here, since the only item painted under the
        // panel in `root` is the scrim, and the scrim reads only `root`'s
        // children (Scrim.washesContent), not the content beside `root`.
        Surface {
            id: ground
            x: -Theme.surface.border
            y: -Theme.surface.border
            width: parent.width + Theme.surface.border
            height: parent.height + 2 * Theme.surface.border
            level: "base"
            surface: "windows"
            solidOnly: true
        }

        // pointer-cursor-exempt: the panel's blank room, not a control
        // keyboard-path: the panel takes no action; its content takes Tab, and Escape dismisses it
        MouseArea {
            anchors.fill: parent
            // MouseArea's own `enabled`: a disabled one leaves a press to
            // the items under it (Qt 6.12 qquickmousearea.cpp,
            // QQuickMouseArea::mousePressEvent).
            enabled: root.open
            acceptedButtons: Qt.AllButtons
            // A MouseArea passes hover, and a wheel no handler accepts, to
            // the items under it.
            hoverEnabled: true
            onWheel: wheel => { wheel.accepted = true; }
        }

        Item {
            id: body
            anchors.fill: parent
            enabled: false
        }
    }
}
