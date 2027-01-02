import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Base item for plugin widgets and registered builtin wrappers. The core
// assigns these properties to plugin widgets after it builds the widget:
// `shell` (the widget's own scoped object), `bar` (the bar API),
// `moduleName` (the plugin id), `settings` (the manifest defaults under
// the plugin's plugins[] row, as every kind receives them) and `frame`,
// what Hide, Settings and a drag
// read and call: `describe()` answers { name, page, readme, keys, stops,
// builtin, owner }, `hide()` takes the widget out of every bar section,
// `openReadme()` opens `readme`, `openSettings()` opens Plugins on
// `page`, `openPage(page, tab)` opens what a BarItem's
// `tooltipPageActivated` names, Plugins on a page and tab or a cited file
// in the core edit route (PageReference), `dragStart`, `dragMove` and
// `dragEnd` take the drag's points and the press that owns them,
// and `dragCancel()` ends a remove
// question.
// `unplaced` marks an unplacedSection mount. Its frame is null, so it
// offers neither Hide nor drag for a position absent from saved layout.
//
// Every widget gets the same right-click menu, with no code in the plugin:
// Hide, then the entries the widget hands in `frameActions`, each
// { label, icon, action }, which a click or Enter runs, then Readme, then
// Settings. Readme opens a bundled plugin's README page on GitHub and is
// absent for an installed plugin. Settings
// opens Plugins on the owning plugin's page through the same link as a
// pane's gear; a builtin opens its bar's page. The entry is absent when
// the plugin has no Settings page. A builtin hides at once; its Settings >
// Bar switch restores it. A plugin widget asks first in a small dialog under the widget,
// which says how to bring the widget back, says whether shortcuts keep
// working, and says when hiding also turns the plugin off. Cancel holds the
// focus, so Enter and Escape change nothing; a press outside closes it too.
// A BarItem keeps the press as a click anywhere on its own box. Its
// reorder preview starts when the pointer leaves the widget. Returning
// to that button before release clicks it and keeps its place.
// A drag shows one copy of the widget under the pointer, on the bar and
// off it, while the widget's place in the bar is the preview gap. A drag
// released far outside the bar puts the widget back where the drag found
// it and asks there, in the same dialog, whether to remove the widget from
// the bar, which is what Hide does; every other answer leaves it there.
// That dialog opens from the pointer, so Cancel holds the focus with no
// focus ring.
// The menu and the dialog are built on the first right click or that
// release and released once both are closed, so a widget at rest holds
// neither.
Item {
    id: root

    property var shell: null
    property QtObject bar: null
    property string moduleName: ""
    property var settings: ({})
    property var frame: null
    property bool unplaced: false
    // Optional real BarItem for the bar host's frame observation. This
    // declaration requests observation, never grants presentation itself.
    property Item presentationItem: null
    property string presentationKey: ""
    // A box this widget draws below the bar in a popup, in the bar's window
    // coordinates, as a PassivePopup's `placedBox`, while that popup shows;
    // empty otherwise. The bar host publishes it (Layers.barCovers), so a
    // passive layer stands clear.
    property rect cover: Qt.rect(0, 0, 0, 0)
    // A saved widget can become unplaced without being destroyed. Close
    // its frame UI before any menu action can use the withdrawn locator.
    onFrameChanged: if (frame === null) {
        frameUi.active = false;
        abandonButton();
    }
    // The widget's own menu entries after Hide, each { label, icon, action }.
    property var frameActions: []
    // The first entry's text and icon. It runs Hide; a builtin the user
    // added from the bar's own menu names it as a removal.
    property string frameHideText: "Hide"
    property string frameHideIcon: "eye-off"

    readonly property int barSize: bar ? bar.barSize : Theme.bar.height
    readonly property bool frameMenuOpen: frameUi.item !== null && frameUi.item.menuOpened
    readonly property bool frameDialogOpen: frameUi.item !== null && frameUi.item.dialogOpened
    readonly property bool frameDragging: dragHandler.active || buttonDragging
    // The texts of the open menu's entries, in order; [] while it is closed.
    readonly property var frameMenuEntries: frameUi.item !== null ? frameUi.item.menuEntries : []

    // Whether the core holds this widget for a drag: it parents the held
    // widget to the bar until the drop, a cancel or a release that asks.
    readonly property bool dragHeld: frameDragging && bar !== null && parent === bar
    opacity: dragHeld && dragImage.item !== null && dragImage.item.visible ? 0 : 1

    // A held drag takes a share of OverlayState, as an open menu does, so
    // no tooltip opens over the widget the user moves or the slot it aims
    // at, and one already shown closes.
    property bool dragCounted: false
    function shareDrag(held) {
        if (held === dragCounted) return;
        dragCounted = held;
        if (held) OverlayState.opened(); else OverlayState.closed();
    }
    onFrameDraggingChanged: shareDrag(frameDragging)
    Component.onDestruction: {
        abandonButton();
        shareDrag(false);
    }

    // Behavior animates changes to this x property alone:
    // https://doc.qt.io/qt-6/qml-qtquick-behavior.html
    // The grabbed widget follows the pointer directly. At rest, intrinsic
    // size changes keep the right section's edge fixed without animation.
    Behavior on x {
        enabled: !root.frameDragging && root.bar !== null
            && root.bar.children.some(item => item.frameDragging === true)
        NumberAnimation { duration: Theme.motion.duration.normal; easing.type: Theme.motion.easing.standard }
    }

    // One setting with a fallback for a missing or null value.
    function setting(name, fallback) {
        const value = settings ? settings[name] : undefined;
        return value === undefined || value === null ? fallback : value;
    }

    // pointer-cursor-exempt: it adds the right click to the widget, whose own controls show the hand
    // keyboard-path: Settings has placement switches for plugins and bar builtins
    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: root.frame !== null && typeof root.frame.hide === "function"
        onTapped: {
            frameUi.active = true;
            frameUi.item.openMenu();
        }
    }

    // A BarItem's PointHandler sees the press before the button takes its
    // exclusive grab. The real item stays where it stood during a preview
    // (Plugins.dragStart). Keep that grab so Qt's handleMove can restore
    // pressed on return and handleRelease can send the one native click.
    property Item button: null
    property var buttonToken: null
    property var buttonFrame: null
    property var buttonPress: null
    property bool buttonDragging: false
    property point buttonOrigin
    property point buttonPosition
    readonly property point pointerPosition: buttonDragging ? buttonPosition : dragHandler.centroid.scenePosition

    function dragPoint() {
        return { x: pointerPosition.x, y: pointerPosition.y };
    }

    function pressButton(item, point, record) {
        if (frame === null || button !== null || dragHandler.active) return;
        button = item;
        buttonToken = {};
        buttonFrame = frame;
        buttonPress = record;
        buttonOrigin = mapToItem(null, 0, 0);
        dragPickup = Qt.point(point.x - buttonOrigin.x, point.y - buttonOrigin.y);
    }

    function moveButton(item, point) {
        if (button !== item) return;
        buttonPosition = point;
        if (buttonDragging) {
            buttonFrame.dragMove(dragPoint(), buttonToken);
            return;
        }
        const x = point.x - buttonOrigin.x;
        const y = point.y - buttonOrigin.y;
        // A widget can be only the height of its button's face. Its
        // BarItem also takes the band above and below that face, including
        // the initial point reported by PointHandler.onPointChanged.
        const band = Math.max(0, (barSize - height) / 2);
        if (x >= 0 && x < width && y >= -band && y < height + band) {
            // Take only the compositor hold at the old drag distances.
            // The button keeps its Qt grab. An open popup already holds
            // the bar and replacing that grab can end the press.
            const distance = Application.styleHints.startDragDistance;
            const dx = Math.round(Math.abs(x - dragPickup.x));
            const dy = Math.round(Math.abs(y - dragPickup.y));
            if (bar !== null && PopupGrab.grab === null && (dy > distance || dx > 2 * distance))
                buttonFrame.holdPress(buttonToken);
            return;
        }
        buttonDragging = true;
        buttonFrame.dragStart(dragPoint(), buttonToken);
    }

    function finishButton(item, reason) {
        if (buttonToken === null || button !== item) return;
        if (buttonPress !== null && reason !== "") {
            buttonPress.reason = reason;
            if (reason === "taken") buttonPress.taken();
        }
        const point = dragPoint();
        const token = buttonToken;
        const owner = buttonFrame;
        button = null;
        buttonToken = null;
        buttonFrame = null;
        buttonPress = null;
        buttonDragging = false;
        // Returning to the button cancels the preview. Its old midpoint
        // can now lie over a different slot after a neighbour has moved.
        finishDrag(owner, point, token, reason !== "drag");
    }

    function cancelButtonPress(token) {
        if (buttonToken === token) abandonButton();
    }

    function abandonButton() {
        if (buttonToken !== null) finishButton(button, "taken");
    }

    function finishDrag(owner, point, token, cancel) {
        if (owner !== null && owner.dragEnd(point, token, cancel) === "ask") {
            frameUi.active = true;
            frameUi.item.asking = true;
            Qt.callLater(frameUi.item.ask, "remove");
        }
    }

    // Where the press holds the widget, from its top-left corner, read
    // when the drag starts. HandlerPoint.scenePressPosition keeps the
    // pickup offset when a drag activates after its threshold (Qt Quick
    // HandlerPoint reference).
    property point dragPickup: Qt.point(0, 0)

    // Custom controls such as a widget's MouseArea still need an exclusive
    // drag to cancel their press. Their handler keeps its distance rule.
    // Until the drag starts, each pointer event compares the motion since
    // the press, in scene pixels on each axis, with the one dragThreshold
    // (QQuickDragHandler::handlePointerEventImpl and
    // QQuickPointerHandlerPrivate::dragOverThreshold(QVector2D), which reads
    // no velocity, qtdeclarative v6.12.1). The handler moves the centroid to
    // the event's point before that comparison
    // (QQuickMultiPointHandler::handlePointerEventImpl), so this binding
    // answers for the event being judged, and one value per event gives
    // each axis its own distance:
    // - off the widget's box, 0, so any motion is a drag;
    // - down or up the bar, startDragDistance (QStyleHints, 10 by default):
    //   Hyprland drops a press whose first motion leaves the bar before the
    //   drag starts (Plugins.qml), and the bar's edge lies half its height
    //   from a press on its middle, so this distance cannot grow;
    // - across the bar, twice that, so a click whose pointer slips past it
    //   still lands on its button, while a drag on a wide widget still
    //   starts within a short reach.
    DragHandler {
        id: dragHandler
        target: null
        acceptedButtons: Qt.LeftButton
        enabled: root.frame !== null && root.button === null
        dragThreshold: {
            const point = centroid.scenePosition;
            const at = root.mapFromItem(null, point.x, point.y);
            if (at.x < 0 || at.y < 0 || at.x >= root.width || at.y >= root.height) return 0;
            const distance = Application.styleHints.startDragDistance;
            return Math.round(Math.abs(point.y - centroid.scenePressPosition.y)) > distance ? distance : 2 * distance;
        }
        onActiveChanged: {
            if (active) {
                const at = root.mapToItem(null, 0, 0);
                const press = dragHandler.centroid.scenePressPosition;
                root.dragPickup = Qt.point(press.x - at.x, press.y - at.y);
                const window = root.QsWindow.window;
                if (window !== null && window.barPressRecord && window.barPressRecord.widget === root)
                    window.barPressRecord.reason = "drag";
                root.frame.dragStart(root.dragPoint(), null);
            }
            // Release commits the last preview; displaced neighbours
            // must not select a new slot without pointer motion.
            else root.finishDrag(root.frame, root.dragPoint(), null, false);
        }
        onActiveTranslationChanged: if (active) root.frame.dragMove(root.dragPoint(), null)
    }

    // The drag image: one copy of the widget, as it drew when the drag
    // started (Item.grabToImage, at the bar window's pixel ratio), with the
    // pointer where the press holds it. The widget is a child of the bar's
    // layer window, which draws nothing outside its box, so the copy is a
    // popup of that window (Quickshell 0.3.1 PopupWindow, an xdg_popup)
    // that follows the pointer on the bar and off it. grabFocus false makes
    // no grab and an empty mask takes no input, so the press stays with the
    // bar. LazyLoader destroys the popup when the drag ends, on a later turn.
    // Until then the drop takes the widget out of its window and back
    // (Plugins.positionBar), which hides and shows a popup anchored there,
    // so the popup shows only while the bar holds the widget.
    LazyLoader {
        id: dragImage
        active: root.dragHeld

        PopupWindow {
            id: image

            property var grab: null

            objectName: "frame-drag-image"
            anchor.window: root.QsWindow.window
            anchor.rect.x: Math.round(root.pointerPosition.x - root.dragPickup.x)
            anchor.rect.y: Math.round(root.pointerPosition.y - root.dragPickup.y)
            anchor.edges: Edges.Top | Edges.Left
            anchor.gravity: Edges.Bottom | Edges.Right
            anchor.adjustment: PopupAdjustment.None
            grabFocus: false
            mask: Region {}
            color: "transparent"
            implicitWidth: Math.max(1, Math.ceil(root.width))
            implicitHeight: Math.max(1, Math.ceil(root.height))
            visible: grab !== null && root.dragHeld

            Image {
                anchors.fill: parent
                // Quickshell sets the empty mask after the first commit, and
                // a surface mapped under the pointer before that takes it.
                // The flag makes the first input region empty too, as in
                // Tooltip.
                Window.onWindowChanged: {
                    const backer = Window.window;
                    if (backer !== null) backer.flags |= Qt.WindowTransparentForInput;
                }
                source: image.grab !== null ? image.grab.url : ""
            }

            Component.onCompleted: {
                const ratio = root.QsWindow.window.devicePixelRatio;
                const size = Qt.size(Math.ceil(root.width * ratio), Math.ceil(root.height * ratio));
                if (!root.grabToImage(result => image.grab = result, size))
                    console.warn("bar widget: drag image of " + root.moduleName + " refused");
            }
        }
    }

    Loader {
        id: frameUi

        // Release the menu and the dialog once neither is open nor about
        // to open.
        function release() {
            if (item !== null && !item.asking && !item.menuOpened && !item.dialogOpened) active = false;
        }

        anchors.fill: parent
        active: false
        sourceComponent: Item {
            id: ui

            readonly property bool menuOpened: hideMenu.opened
            readonly property bool dialogOpened: dialogWindow.visible
            readonly property var menuEntries: hideMenu.opened ? hideMenu.items().filter(entry => entry.visible).map(entry => entry.text) : []
            // Hide or a far drop was chosen and the dialog has not opened yet.
            property bool asking: false
            // What the dialog asks: "hide" from the menu, "remove" from a drop.
            property string question: "hide"
            // What the open dialog says, read from `frame` when it opens.
            property var facts: ({ name: "", page: "", keys: [], stops: false, builtin: false, owner: "" })
            property string settingsPage: ""
            property string readme: ""

            function openMenu() {
                const facts = root.frame.describe();
                settingsPage = facts.page;
                readme = facts.readme;
                hideMenu.open("pointer");
            }

            // The entry's handler connects before Menu's open-time closers.
            // A synchronous action can rebuild the Repeater and destroy those
            // connections during triggered, so this owner closes first.
            // https://doc.qt.io/qt-6/signalsandslots.html#signals
            function triggerFrameAction(index) {
                const action = root.frameActions[index].action;
                hideMenu.close(true);
                action();
            }

            function ask(kind) {
                asking = false;
                if (root.frame === null) return;
                question = kind;
                facts = root.frame.describe();
                dialogWindow.visible = true;
                Qt.callLater(() => dialog.forceActiveFocus(Qt.OtherFocusReason));
            }

            // The dialog's share of OverlayState, taken as Popover takes its own.
            property bool counted: false
            function share(open) {
                if (open === counted) return;
                counted = open;
                if (open) OverlayState.opened(); else OverlayState.closed();
            }
            Component.onDestruction: share(false)

            onMenuOpenedChanged: if (!menuOpened) Qt.callLater(frameUi.release)
            onDialogOpenedChanged: {
                if (dialogOpened) return;
                if (question === "remove" && root.frame !== null) root.frame.dragCancel();
                Qt.callLater(frameUi.release);
            }

            Menu {
                id: hideMenu

                // Repeater inserts its delegates in index order. Keep the
                // suffix in that same segment, not beside a replaceable batch.
                // https://doc.qt.io/qt-6/qml-qtquick-repeater.html#details
                Repeater {
                    model: root.frameActions.length + 3
                    MenuItem {
                        required property int index
                        readonly property int actionIndex: index - 1
                        readonly property string role: index === 0 ? "hide"
                            : index <= root.frameActions.length ? "action"
                            : index === root.frameActions.length + 1 ? "readme" : "settings"

                        text: role === "hide" ? root.frameHideText
                            : role === "action" ? root.frameActions[actionIndex].label
                            : role === "readme" ? "Readme" : "Settings"
                        iconName: role === "hide" ? root.frameHideIcon
                            : role === "action" ? root.frameActions[actionIndex].icon
                            : role === "readme" ? "book" : "settings"
                        disabledReason: role === "action" ? root.frameActions[actionIndex].disabledReason || "" : ""
                        visible: role === "readme" ? ui.readme !== ""
                            : role === "settings" ? ui.settingsPage !== "" : true

                        onTriggered: {
                            if (role === "action") {
                                ui.triggerFrameAction(actionIndex);
                            } else if (role === "hide") {
                                // The menu's grab ends before the dialog takes its own.
                                if (root.frame.describe().builtin) {
                                    const reply = root.frame.hide();
                                    if (reply !== "ok") console.warn("bar widget: hide " + root.moduleName + " " + reply);
                                    return;
                                }
                                ui.asking = true;
                                Qt.callLater(ui.ask, "hide");
                            } else if (role === "readme") {
                                const reply = root.frame.openReadme();
                                if (reply !== "ok") console.warn("bar widget: readme of " + root.moduleName + " " + reply);
                            } else {
                                const reply = root.frame.openSettings();
                                if (reply !== "ok") console.warn("bar widget: settings of " + root.moduleName + " " + reply);
                            }
                        }
                    }
                }
            }

            PopupWindow {
                id: dialogWindow

                anchor.item: ui
                anchor.edges: Edges.Bottom | Edges.Left
                anchor.gravity: Edges.Bottom | Edges.Right
                anchor.adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
                anchor.margins.bottom: -Theme.popover.gap
                grabFocus: true
                visible: false
                color: "transparent"
                implicitWidth: Math.max(1, OverlayState.widthFor(ui, Theme.dialog.width))
                implicitHeight: Math.max(1, dialog.implicitHeight)
                onVisibleChanged: ui.share(visible)

                DismissScope {
                    popup: dialogWindow
                    anchor: ui

                    Dialog {
                        id: dialog
                        anchors.fill: parent
                        title: ui.question === "remove" ? "Remove " + ui.facts.name + " from the bar?" : "Hide " + ui.facts.name + "?"
                        // The words that name the page open it, as the
                        // menu's Settings entry does; with no manager
                        // window `page` is "" and they read as words.
                        message: ui.facts.name + " leaves the bar. To show it again, turn on "
                            + (ui.facts.builtin ? "Show on the bar under " + ui.facts.name + " on the " + ui.facts.owner : (ui.facts.stops ? "Enabled" : "Show in bar") + " on its")
                            + " [page in Plugins](page:" + ui.facts.page + ")." + (ui.facts.stops ? " Hiding it also turns it off." : "")
                        onMessagePageActivated: {
                            dialogWindow.visible = false;
                            const reply = root.frame.openSettings();
                            if (reply !== "ok") console.warn("bar widget: settings of " + root.moduleName + " " + reply);
                        }
                        actions: [{ label: "Cancel", role: "cancel", focused: true }, { label: ui.question === "remove" ? "Remove" : "Hide", role: "accept", variant: "danger" }]
                        onAccepted: {
                            dialogWindow.visible = false;
                            const reply = root.frame.hide();
                            if (reply !== "ok") console.warn("bar widget: hide " + root.moduleName + " " + reply);
                        }
                        onRejected: dialogWindow.visible = false

                        Label {
                            text: "Its shortcuts still work."
                            visible: ui.facts.keys.length > 0 && !ui.facts.stops
                        }
                    }
                }
            }

            readonly property AnchorTracker tracker: AnchorTracker { popup: dialogWindow; anchor: ui }
        }
    }
}
