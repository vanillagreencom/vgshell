import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.Commons
import "TrayLogic.js" as TrayLogic

// One tray icon, `size` square, from the image source Quickshell resolves
// for the item, its `?path=` search folder included. A tinted icon draws
// in `tint` through one MultiEffect, which samples the icon kept as a
// hidden layer: a symbolic icon always, since it ships a fixed fill the
// host is meant to recolour, and a full-colour icon while `fullColor`
// holds, its brightness first mapped onto the tint so its detail stays
// in view on a light or a dark tint (TrayLogic.lift). An untinted icon
// draws its own colours.
Item {
    id: root

    property string source: ""
    property real size: 0
    property color tint: "transparent"
    property bool fullColor: true
    readonly property bool symbolic: TrayLogic.isSymbolic(source)
    readonly property bool tinted: symbolic || fullColor
    // White contrasts more with a dark tint. Theme.contrastOf answers a
    // colour code (Theme.toColor), so it is read as a colour here.
    readonly property color tintContrast: Theme.contrastOf(tint)
    readonly property bool darkTint: tintContrast.r > 0.5
    readonly property var lift: TrayLogic.lift(symbolic, tint, darkTint)

    implicitWidth: size
    implicitHeight: size

    IconImage {
        id: image
        anchors.fill: parent
        source: root.source
        visible: !root.tinted
        layer.enabled: root.tinted
    }

    MultiEffect {
        anchors.fill: image
        source: image
        visible: root.tinted
        colorization: 1
        colorizationColor: root.tint
        contrast: root.lift.contrast
        brightness: root.lift.brightness
        saturation: root.lift.saturation
    }
}
