.pragma library

// Keyboard navigation rules for qs.Ui composites. `KeyNav.qml` and the
// node control test both use this file, so key intent, roving movement,
// type-ahead, reveal math, activation, a click's opener, the input that
// last moved the focus and shortcut label spelling have one
// implementation. That input is this file's one piece of state: the
// engine loads a library once for all the files that name it, so every
// surface reads the same one.

var KEY = {
    Tab: 0x01000001,
    Backtab: 0x01000002,
    Return: 0x01000004,
    Enter: 0x01000005,
    Delete: 0x01000007,
    Home: 0x01000010,
    End: 0x01000011,
    Left: 0x01000012,
    Up: 0x01000013,
    Right: 0x01000014,
    Down: 0x01000015,
    PageUp: 0x01000016,
    PageDown: 0x01000017,
    F10: 0x01000039,
    Menu: 0x01000055,
    Space: 0x20
};

var MOD = {
    Shift: 0x02000000,
    Control: 0x04000000,
    Alt: 0x08000000,
    Meta: 0x10000000
};

// Qt::FocusReason (qnamespace.h), so the input rules below run under node.
var REASON = {
    Mouse: 0,
    Tab: 1,
    Backtab: 2,
    ActiveWindow: 3,
    Shortcut: 5,
    Other: 7
};

function has(modifiers, flag) {
    return (modifiers & flag) !== 0;
}

function plain(modifiers) {
    return (modifiers & (MOD.Control | MOD.Alt | MOD.Meta)) === 0;
}

// Convert a key press into a navigation action. With `textEntry` true, a
// text field keeps Home, End, Left, Right and Space for its caret and text,
// while list movement stays on Up, Down, PageUp, PageDown, Ctrl+Home,
// Ctrl+End and Enter.
function intent(key, modifiers, orientation, textEntry, options) {
    options = options || {};
    var spaceActivates = options.spaceActivates !== false;
    var crossAxis = options.crossAxis === true;
    var horizontal = orientation === "horizontal";
    var both = orientation === "both";
    if (has(modifiers, MOD.Control)) {
        if (key === KEY.Tab || key === KEY.PageDown) return has(modifiers, MOD.Shift) ? "tabPrev" : "tabNext";
        if (key === KEY.Backtab || key === KEY.PageUp) return "tabPrev";
    }
    if (((key === KEY.F10 && has(modifiers, MOD.Shift)) || key === KEY.Menu) && (modifiers & (MOD.Control | MOD.Alt | MOD.Meta)) === 0) return "menu";
    if (textEntry) {
        if (key === KEY.Home && has(modifiers, MOD.Control)) return "first";
        if (key === KEY.End && has(modifiers, MOD.Control)) return "last";
        if (key === KEY.PageUp) return "pagePrev";
        if (key === KEY.PageDown) return "pageNext";
        if ((key === KEY.Return || key === KEY.Enter) && plain(modifiers)) return "activate";
        if ((key === KEY.Up || key === KEY.Down) && plain(modifiers)) return key === KEY.Up ? "prev" : "next";
        return "";
    }

    if (!plain(modifiers)) return "";
    if (key === KEY.Delete) return "remove";
    if (key === KEY.Home) return "first";
    if (key === KEY.End) return "last";
    if (key === KEY.PageUp) return "pagePrev";
    if (key === KEY.PageDown) return "pageNext";
    if (key === KEY.Return || key === KEY.Enter) return "activate";
    if (key === KEY.Space) return spaceActivates ? "activate" : "";
    if (horizontal || both) {
        if (key === KEY.Left) return "prev";
        if (key === KEY.Right) return "next";
    }
    if (crossAxis) {
        if (key === KEY.Left) return "crossPrev";
        if (key === KEY.Right) return "crossNext";
    }
    if (!horizontal || both) {
        if (key === KEY.Up) return "prev";
        if (key === KEY.Down) return "next";
    }
    return "";
}

function reachableAt(reachable, index) {
    return reachable === undefined || reachable === null || reachable(index);
}

// Move from `index` by `delta`, skipping unreachable entries. A wrapped
// move walks entry by entry. An unwrapped page move lands on the nearest
// reachable entry at or before the page target for a forward move, or at or
// after the target for a backward move, and otherwise stays put.
function step(index, count, delta, wrap, reachable) {
    if (count <= 0) return -1;
    if (index < 0 || index >= count) return edge(count, reachable, delta < 0);
    if (!wrap && Math.abs(delta) > 1) {
        var target = Math.max(0, Math.min(count - 1, index + delta));
        if (delta > 0) {
            for (var down = target; down > index; down--) if (reachableAt(reachable, down)) return down;
        } else {
            for (var up = target; up < index; up++) if (reachableAt(reachable, up)) return up;
        }
        return reachableAt(reachable, index) ? index : edge(count, reachable, delta < 0);
    }
    var at = index;
    for (var seen = 0; seen < count; seen++) {
        at += delta;
        if (wrap) {
            at = (at % count + count) % count;
        } else if (at < 0 || at >= count) {
            at = delta > 0 ? count - 1 : 0;
            break;
        }
        if (reachableAt(reachable, at)) return at;
    }
    return reachableAt(reachable, index) ? index : edge(count, reachable, delta < 0);
}

function edge(count, reachable, toLast) {
    if (count <= 0) return -1;
    if (toLast) {
        for (var i = count - 1; i >= 0; i--) if (reachableAt(reachable, i)) return i;
    } else {
        for (var j = 0; j < count; j++) if (reachableAt(reachable, j)) return j;
    }
    return -1;
}

function pageRows(viewHeight, rowHeight) {
    if (viewHeight <= 0 || rowHeight <= 0) return 1;
    return Math.max(1, Math.floor(viewHeight / rowHeight));
}

// Extend the current type-ahead buffer with `letter` and find the first
// reachable label starting with it after `from`, falling back to the single
// new letter when the longer buffer has no match.
function typeAhead(typed, letter, labels, reachable, from) {
    var lower = String(letter).toLowerCase();
    var wanted = String(typed).toLowerCase() + lower;
    var found = findPrefix(wanted, labels, reachable, from, typed !== "");
    if (found === -1) {
        wanted = lower;
        found = findPrefix(wanted, labels, reachable, from, false);
    }
    return { typed: wanted, index: found };
}

// Find the first reachable label that starts with `prefix`, wrapping once.
function findPrefix(prefix, labels, reachable, from, includeCurrent) {
    var count = labels.length;
    if (count <= 0) return -1;
    var start = from >= 0 && from < count ? from + (includeCurrent ? 0 : 1) : 0;
    for (var offset = 0; offset < count; offset++) {
        var index = (start + offset) % count;
        if (reachableAt(reachable, index) && String(labels[index]).toLowerCase().indexOf(prefix) === 0) return index;
    }
    return -1;
}

// Return a printable character only when no command modifier is held.
function printable(text, modifiers) {
    if (!plain(modifiers) || text === undefined || text.length !== 1) return "";
    var code = text.charCodeAt(0);
    return code > 32 && code !== 127 ? text : "";
}

// Return the scroll offset that reveals an item inside a vertical viewport.
// A move lands on a whole pixel, rounded away from the item: Qt 6.12.0's
// Flickable rounds a fractional in-bounds position at its next fixup
// (QQuickFlickablePrivate::fixup, qquickflickable.cpp), which would move
// the view again after the reveal, as a scroll the reveal did not make.
function revealY(itemY, itemHeight, contentY, viewHeight, margin) {
    var top = itemY - margin;
    var bottom = itemY + itemHeight + margin;
    if (top < contentY) return Math.max(0, Math.floor(top));
    if (bottom > contentY + viewHeight) return Math.max(0, Math.ceil(bottom - viewHeight));
    return contentY;
}

function shown(item, stop) {
    for (var at = item; at !== null && at !== undefined && at !== stop; at = at.parent) {
        if (at.visible === false) return false;
    }
    return item !== null && item !== undefined && item.visible !== false;
}

function canTabFocus(item) {
    if (item === null || item === undefined || item.enabled === false || item.visible === false) return false;
    return item.forceActiveFocus !== undefined && (item.activeFocusOnTab === true || item.focusPolicy === Qt.StrongFocus || item.focusPolicy === Qt.TabFocus);
}

function focusables(root) {
    var out = [];
    for (var i = 0; i < root.children.length; i++) {
        var child = root.children[i];
        if (!shown(child, root) || child.enabled === false) continue;
        if (child !== root && canTabFocus(child)) out.push(child);
        out = out.concat(focusables(child));
    }
    return out;
}

function contains(ancestor, item) {
    for (var at = item; at !== null && at !== undefined; at = at.parent) {
        if (at === ancestor) return true;
    }
    return false;
}

// Initial focus uses Qt's existing reason. Re-focusing an active scope does
// not reset its focused child, so reset that child only inside this target.
function focusInitial(target, window) {
    target.forceActiveFocus(Qt.OtherFocusReason);
    const focused = window === null || window === undefined ? null : window.activeFocusItem;
    let owner = target;
    if (contains(target, focused)) {
        owner = focused;
        while (owner !== target && !("focusReason" in owner)) owner = owner.parent;
    }
    if ("focusReason" in owner) owner.focusReason = Qt.OtherFocusReason;
}

// Accepted navigation can leave an already focused Qt Control's reason
// unchanged. Update Qt's own reason so its visualFocus shows navigation;
// never take focus from another receiver or mark a programmatic move.
function focusNavigation(target) {
    noteNavigation();
    if (target !== null && target !== undefined && target.activeFocus && "focusReason" in target)
        target.focusReason = REASON.Shortcut;
}

// The input that last moved the keyboard focus, `key` or `pointer` (D154).
// A focus reason cannot tell a Tab key from code that passes
// Qt.TabFocusReason, as a host does when it hands the focus back after a
// page or dialog closes. Before any input, focus keeps its reason's ring.
// REVISIT(D154): read the input from Qt once it exposes what moved the focus.
var input = { last: "key" };

var NAVIGATION = ["prev", "next", "crossPrev", "crossNext", "first", "last", "pagePrev", "pageNext", "tabPrev", "tabNext"];

// Whether a key press moves the keyboard focus: plain Tab or Backtab, which
// Qt moves along its focus chain unless Control or Alt is held
// (QQuickItemPrivate::deliverKeyEvent, Qt 6.12.1), or a composite's
// movement key. In text entry the caret keeps Left, Right, Home and End.
function navigationKey(key, modifiers, textEntry) {
    if ((key === KEY.Tab || key === KEY.Backtab) && (modifiers & (MOD.Control | MOD.Alt)) === 0) return true;
    return NAVIGATION.indexOf(intent(key, modifiers, "both", textEntry, { crossAxis: true })) !== -1;
}

// Record a key press that reached the focused item; true when it moves
// the focus.
function noteKey(key, modifiers, textEntry) {
    if (!navigationKey(key, modifiers, textEntry)) return false;
    noteNavigation();
    return true;
}

// Record the navigation keys of every press in `window` from `keys`, its
// root item's Keys. Qt hands a press to the focused item as a
// ShortcutOverride that climbs to the root while no item accepts it
// (QQuickDeliveryAgentPrivate::deliverKeyEvent, Qt 6.12.1), so a press on
// an item that draws no ring, such as a page or a dialog's card, is
// recorded before Qt moves the focus. The objectName marks a watched Keys,
// which goes with its window, so no list of windows outlives them.
var WATCHED = "KeyNavLogic.watchKeys";
function watchKeys(window, keys) {
    if (window === null || window === undefined || keys === null || keys === undefined || keys.objectName === WATCHED) return;
    keys.objectName = WATCHED;
    keys.shortcutOverride.connect(function (event) {
        const focused = window.activeFocusItem;
        noteKey(event.key, event.modifiers, focused !== null && focused !== undefined && "cursorPosition" in focused);
    });
}

// Record a focus move a key made that reached no item first.
function noteNavigation() {
    input.last = "key";
}

// Record a press on a control that already holds the focus: Qt gives no
// focus reason for it (QQuickItem::setFocus returns early).
function notePointer() {
    input.last = "pointer";
}

// Record input that picked an entry and took no focus, such as a menu
// entry, which is not a Tab stop.
function notePick(byKey) {
    if (byKey) noteNavigation();
    else notePointer();
}

// Record focus that arrived for `reason` and return whether its ring
// shows. A click on a control gives it the mouse reason.
function arrived(reason) {
    if (reason === REASON.Mouse) notePointer();
    return ringShown(reason);
}

// Whether focus held for `reason` shows the ring: a reason a key gives,
// while a key moved the focus last.
function ringShown(reason) {
    if (input.last === "pointer") return false;
    if (input.last !== "key") throw new Error("KeyNavLogic: input=" + input.last);
    return reason === REASON.Tab || reason === REASON.Backtab || reason === REASON.Shortcut;
}

// Hand the focus back to `target` after a page, dialog or popup closes.
// The reason follows the last input, so Qt's visualFocus, which tooltips
// and `opener` read, agrees with the ring. Re-focusing an already active
// Qt Control can keep its previous reason, so set it there too.
function returnFocus(target) {
    const reason = input.last === "key" ? REASON.Tab : REASON.Other;
    target.forceActiveFocus(reason);
    if (target.activeFocus && "focusReason" in target) target.focusReason = reason;
}

// Activate a button-like object without click() or animateClick(), because
// those re-focus with the mouse focus reason and hide the focus ring. A
// control its `disabledReason` locks (DisabledReason) stays enabled and
// takes no activation either.
function activate(control) {
    if (control === null || control === undefined || control.enabled === false) return false;
    if (control.lock !== undefined && control.lock !== null && control.lock.locked === true) {
        control.lock.showReason();
        return false;
    }
    if (control.checkable === true || control.autoExclusive === true) {
        if (control.autoExclusive === true) {
            control.checked = true;
        } else {
            control.checked = !control.checked;
        }
        if (typeof control.toggled === "function") control.toggled();
    }
    if (typeof control.clicked === "function") control.clicked();
    return true;
}

// The input that clicked `control`, as a Menu's `open` names it: `key`
// while the control shows keyboard focus a key moved, which Space and
// `activate` keep, else `pointer`. A press re-focuses a Qt Control that
// takes click focus with the mouse focus reason, and visualFocus holds only
// for the Tab, Backtab and Shortcut reasons
// (https://doc.qt.io/qt-6/qml-qtquick-controls-control.html#visualFocus-prop).
function opener(control) {
    return control.visualFocus === true && input.last === "key" ? "key" : "pointer";
}

// A contextual explanation needs key data, not the key editor's guidance.
// Keep resolution and spelling together so neither consumer parses copy.
function shortcutLabel(shortcut, resolved, text) {
    if (shortcut === undefined || shortcut === null || String(shortcut).trim() === "") return { kind: "resolved", caps: [] };
    var parts = String(shortcut).split("+");
    var out = [];
    for (var i = 0; i < parts.length; i++) {
        var part = parts[i].trim();
        if (part === "") continue;
        var label = display(part, resolved, text);
        if (label === null) return { kind: "unresolved" };
        out.push(label);
    }
    return { kind: "resolved", caps: out };
}

// An unnamed chord is guidance, not a mixture of keys and an action.
function keyCaps(shortcut, resolved) {
    var label = shortcutLabel(shortcut, resolved);
    return label.kind === "unresolved" ? [UNNAMED_KEY] : label.caps;
}

// Running text names punctuation; caps keep the symbol printed on the key.
// Keep the resolution tag so a problem line never presents guidance as a key.
function shortcutText(shortcut, resolved) {
    var label = shortcutLabel(shortcut, resolved, true);
    return { kind: label.kind, text: label.kind === "unresolved" ? UNNAMED_KEY : label.caps.join("+") };
}

var UNNAMED_KEY = "Set a shortcut in [Settings](page:vgs.settings)";

// Printable symbolic keys come from the capture judge's canonical names.
// The QML reader and Node consumers seed the same input to the formatter.
function symbolNames(captureNames) {
    var names = {};
    for (var code of Object.keys(captureNames)) {
        var value = Number(code);
        if (value > 32 && value < 127)
            names[captureNames[code]] = { keysym: captureNames[code], codepoint: value };
    }
    return names;
}

// Native names are the existing xkb-keys helper's base-level keysym and
// Unicode codepoint, not the physical position or a shifted symbol.
function display(key, resolved, text) {
    var upper = key.toUpperCase();
    var physical = /^CODE:[0-9]+$/.test(upper);
    if (physical) upper = "CODE:" + String(Number(upper.slice(5)));
    var native = resolved === undefined || resolved === null ? null : resolved[upper];
    if (physical && (native === undefined || native === null)) return null;
    if (native !== undefined && native !== null) {
        if (native.codepoint > 32 && native.codepoint !== 127) {
            if (text && native.codepoint < 127 && /[^A-Za-z0-9]/.test(String.fromCodePoint(native.codepoint)))
                return display(native.keysym);
            return String.fromCodePoint(native.codepoint).toUpperCase();
        }
        key = native.keysym;
        upper = key.toUpperCase();
    }
    var names = {
        "SUPER": "Super",
        "META": "Super",
        "CTRL": "Ctrl",
        "CONTROL": "Ctrl",
        "SHIFT": "Shift",
        "ALT": "Alt",
        "RETURN": "Enter",
        "ENTER": "Enter",
        "ESC": "Esc",
        "ESCAPE": "Esc",
        "SPACE": "Space",
        "PAGEUP": "PageUp",
        "PAGEDOWN": "PageDown",
        "PGUP": "PageUp",
        "PGDN": "PageDown",
        "LEFT": "Left",
        "RIGHT": "Right",
        "UP": "Up",
        "DOWN": "Down",
        "CONTROL_R": "Right Ctrl",
        "CONTROL_L": "Left Ctrl",
        "ALT_R": "Right Alt",
        "ALT_L": "Left Alt",
        "ISO_LEVEL3_SHIFT": "Right Alt"
    };
    return names[upper] !== undefined ? names[upper] : upper.length === 1 ? upper : key.charAt(0).toUpperCase() + key.slice(1).toLowerCase();
}

// Only current defaults and configured shortcuts are retained by the QML
// reader. An edit cannot leave historical key names in its session cache.
function physicalKeys(shortcuts) {
    var codes = {};
    for (var shortcut of shortcuts) {
        if (typeof shortcut !== "string") continue;
        for (var part of shortcut.split("+")) {
            if (/^code:[0-9]+$/i.test(part.trim()))
                codes["code:" + String(Number(part.trim().slice(5)))] = true;
        }
    }
    return Object.keys(codes).sort();
}
