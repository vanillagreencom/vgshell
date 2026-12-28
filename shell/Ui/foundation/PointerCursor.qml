import QtQuick
import QtQuick.Templates as T
import qs.Ui // The shell needs the module to resolve PointerCursor's enum names.

// The pointing hand over a clickable item: declared as a direct child of
// the item that takes the click, it shows `Qt.PointingHandCursor` while the
// pointer rests on that item. It is the one place the shell names the hand;
// `scripts/check-pointer-cursor.py` refuses a click area without it.
// Qt picks no cursor from a disabled item, so a disabled control shows the
// cursor of what lies under it, the arrow on a bare surface. A text input
// inside the item keeps its I-beam, since Qt asks the topmost item under the
// pointer first. The handler is passive: it takes no press and blocks no
// hover from the items under it.
//
// Qt 6.12.1 drops the click of a held press or a double click when
// pressAndHold or doubleClicked has a listener. Its connection mask has
// one bit for every 64th signal, so an unrelated listener can also drop
// the click. Listening for both gives every button the same Qt behavior,
// and every button then needs the same recovery.
// https://github.com/qt/qtdeclarative/blob/v6.12.1/src/quicktemplates/qquickabstractbutton.cpp
// (handleRelease, keyReleaseEvent, mouseDoubleClickEvent, timerEvent)
// https://github.com/qt/qtdeclarative/blob/v6.12.1/src/qml/qml/qqmldata_p.h
// (isIndexInConnectionMask, signalHasEndpoint)
// Remove this recovery when Qt checks the right signal's connections.
// An item that is no Qt button, such as a MouseArea, keeps its own clicks.
HoverHandler {
    id: root
    cursorShape: Qt.PointingHandCursor

    enum Press { Idle, Down, CheckHandled, Held, HeldDrag, Released, ReleasedNeedsCheck, ReleasedDrag }
    enum Suppression { NoSuppression, DoubleSuppression, HoldSuppression }

    readonly property Connections recovery: Connections {
        target: root.parent as T.AbstractButton
        property int press: PointerCursor.Idle
        // Qt updates pressX on release too. Only a passive handler on the
        // switch can distinguish a move from a release at a new point.
        readonly property Component switchWatcher: Component {
            PointHandler {
                onPointChanged: if (active) root.recovery.trackDrag(point)
            }
        }
        Component.onCompleted: if (target instanceof T.Switch) switchWatcher.createObject(target)
        // Qt can carry its suppression flags past an ungrab or a release,
        // including from a hold into a later programmatic click().
        property int suppression: PointerCursor.NoSuppression

        function finishRelease() {
            const dragged = press === PointerCursor.ReleasedDrag;
            const checkOwed = dragged || press === PointerCursor.ReleasedNeedsCheck;
            if (!checkOwed && press !== PointerCursor.Released) return;
            press = PointerCursor.Idle;
            const button = target;
            if (button === null || !button.enabled || !button.visible) return;
            // A held release skips nextCheckState and its toggled signal.
            if (checkOwed && button.checkable && !(button.autoExclusive && button.checked)) {
                const wasChecked = button.checked;
                // A switch drag chooses the final side and settles the knob
                // even when the checked state stays the same (QQuickSwitch::nextCheckState).
                if (!dragged || (button.position > 0.5) !== wasChecked) button.toggle();
                else button.position = wasChecked ? 1 : 0;
                if (button.checked !== wasChecked) button.toggled();
            }
            if (button.enabled && button.visible) button.clicked();
        }

        function onPressed() {
            // Settle an earlier release even if another input event arrived
            // before callLater had a chance to run.
            finishRelease();
            press = PointerCursor.Down;
        }
        function onToggled() {
            if (press === PointerCursor.Down || press === PointerCursor.Held || press === PointerCursor.HeldDrag)
                press = PointerCursor.CheckHandled;
        }
        function onPressAndHold() {
            suppression = PointerCursor.HoldSuppression;
            press = PointerCursor.Held;
        }
        function trackDrag(point) {
            // Qt clamps position at either end of the track. A drag can
            // therefore leave position unchanged throughout the press.
            if (press !== PointerCursor.Held) return;
            const hints = Application.styleHints;
            const fast = hints.startDragVelocity > 0 && Math.abs(point.velocity.x) > hints.startDragVelocity
                && (point.device.type === PointerDevice.TouchScreen || (point.device.capabilities & PointerDevice.Velocity));
            if (!fast && Math.abs(point.position.x - point.pressPosition.x) <= hints.startDragDistance) return;
            const track = target.indicator;
            if (track === null) return;
            const start = track.mapFromItem(target, point.pressPosition.x, 0).x;
            const end = track.mapFromItem(target, point.position.x, 0).x;
            if ((start >= 0 && start <= track.width) || (end >= 0 && end <= track.width))
                press = PointerCursor.HeldDrag;
        }
        function onDoubleClicked() {
            if (suppression === PointerCursor.NoSuppression) suppression = PointerCursor.DoubleSuppression;
            // Qt owns the check state on a double, even when it keeps the
            // same value (a switch drag can end on the side it started on).
            // A mouse double arrives on press. A finger double arrives
            // after released. A right double may arrive with neither.
            if (press === PointerCursor.Down && target.pressed) press = PointerCursor.CheckHandled;
            else if (press === PointerCursor.Released || press === PointerCursor.ReleasedNeedsCheck || press === PointerCursor.ReleasedDrag) {
                press = PointerCursor.Released;
                Qt.callLater(finishRelease);
            }
        }
        function onReleased() {
            // Auto-repeat sends released while the real press is still down.
            if (target.pressed) return;
            const checkOwed = press === PointerCursor.Held
                || (press === PointerCursor.Down && suppression === PointerCursor.HoldSuppression);
            // A fast drag may have moved the knob before the hold timer fired.
            const moved = press === PointerCursor.Held && target instanceof T.Switch
                && target.position !== (target.checked ? 1 : 0);
            if (press === PointerCursor.HeldDrag || moved) press = PointerCursor.ReleasedDrag;
            else press = checkOwed ? PointerCursor.ReleasedNeedsCheck : PointerCursor.Released;
            // Qt can still send clicked after released, e.g. when Space
            // finished the press. Let that consume the release first.
            if (suppression !== PointerCursor.NoSuppression) Qt.callLater(finishRelease);
        }
        function onClicked() { if (!target.pressed) press = PointerCursor.Idle; }
        function onCanceled() { press = PointerCursor.Idle; }
    }
}
