import QtQuick
import qs.Commons
import qs.Ui
import "../foundation/HintGround.js" as HintGround

// A Flow wraps only between children, keeping each key cap whole:
// https://doc.qt.io/qt-6/qml-qtquick-flow.html
Flow {
    id: root

    property string shortcut: ""
    // The caps show a field's value, not a key hint (Kbd.value).
    property bool value: false
    // A shortcut editor can wrap a chord between complete key caps.
    readonly property real naturalWidth: children.reduce((sum, child) => sum + (child.visible ? child.implicitWidth : 0), 0)
        + (linked ? 0 : Math.max(0, caps.length - 1) * spacing)
    width: naturalWidth
    // A plate, private fill or outside surface the ancestor cannot publish.
    property var backgroundContext: null
    // Resolved once for every cap of the chord.
    readonly property var ground: Theme.hintContext(backgroundContext, () => HintGround.groundUnder(root, Window.window))
    readonly property color ink: Theme.keyHintInk(ground, value ? "value" : "key")
    readonly property var caps: ShortcutLabels.keyCaps(shortcut)
    readonly property bool linked: caps.some(cap => PageReference.parse(String(cap)).page !== "")
    signal pageActivated(string page, string tab)

    spacing: Theme.space.sm
    visible: caps.length > 0

    Repeater {
        model: root.linked ? [] : root.caps
        Kbd { text: PageReference.plain(String(modelData)); value: root.value; ink: root.ink }
    }
    Loader {
        active: root.linked
        // An inactive Loader retains its last implicit size. Keep it out
        // of the Flow and naturalWidth once the key has a name.
        visible: active
        width: Math.min(implicitWidth, root.width)
        sourceComponent: LinkText {
            width: parent.width
            wrapMode: Text.Wrap
            text: root.caps.join("+")
            role: root.value ? "item" : "keyHint"
            color: root.ink
            onPageActivated: (page, tab) => root.pageActivated(page, tab)
        }
    }
}
