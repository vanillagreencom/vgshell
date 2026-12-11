import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Core
import qs.Commons
import qs.Ui

// Overlays hold the keyboard until teardown so Compositor reveal waits.
// Panels and menus close only on outside presses or unaccepted Escape;
// losing on-demand keyboard focus must not close them.
// An overlay plugin owns outside-press behavior, including other screens
// through its optional pressedOnOtherScreen().
PanelWindow {
    id: win

    required property string pluginId
    required property string kind
    required property var request
    signal built(var instance)
    signal dismissed()

    // Placed by the opening summon's bar section when it names one, else by
    // the plugin's `placement` setting. A plugin whose box keeps its own
    // room at the screen edges declares it as `edgeInsets`, { top, bottom,
    // side }, which replaces the host's gap (PluginLogic.surfacePlacement).
    readonly property var place: {
        const settings = Registry.settingsOf(pluginId);
        const insets = slot.instance !== null ? slot.instance.edgeInsets : undefined;
        return PluginLogic.surfacePlacement(kind, settings, Theme.space.md, request ? request.zone : "", insets);
    }
    readonly property string placeError: place.error
    // At completion for the first placement, which emits no change, and on
    // each change, as an entry's edgeInsets arrive once its slot builds.
    onPlaceErrorChanged: reportPlace()
    function reportPlace() {
        if (placeError !== "") console.error("summon host: " + pluginId + " " + placeError);
    }
    readonly property bool catches: PluginLogic.layerCatchesOutside(kind)

    screen: request ? request.screen : null
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: place.exclusion === "ignore" ? ExclusionMode.Ignore : ExclusionMode.Normal
    exclusiveZone: 0
    color: "transparent"
    // A plugin whose manifest sets `glassMaterial` holds only glass cards
    // here, so while the Glass page's style is Clear its layer maps under
    // the material namespace (HyprlandLayer.MATERIAL_NAMESPACES) and its
    // GlassSurfaces may draw Clear. Quickshell reads a layer's namespace
    // only when it makes the surface (WlrLayershell `namespace`: "Cannot be
    // set after windowConnected"; LayerSurface passes it to
    // get_layer_surface) and makes a new surface on every show
    // (WlrLayershell::deleteOnInvisible), so a style change while the
    // surface shows remaps it: hidden, renamed, shown again on the next
    // turn, its keyboard record renamed with it.
    readonly property bool wantsMaterial: Registry.manifests[pluginId] !== undefined && Registry.manifests[pluginId].glassMaterial === true
        && Theme.glassStyle === "clear"
    property bool glassMaterial: wantsMaterial
    // Set by unmap(): the surface is leaving and is never shown again.
    property bool leaving: false
    WlrLayershell.namespace: "vgs:" + kind + (glassMaterial ? "-glass" : "")
    onWantsMaterialChanged: remap()
    readonly property int shellLayer: place.layer === "top" ? WlrLayer.Top : WlrLayer.Overlay
    WlrLayershell.layer: shellLayer
    readonly property bool exclusiveKeyboard: PluginLogic.layerKeyboardFocus(kind, false) === "exclusive"
    WlrLayershell.keyboardFocus: exclusiveKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
    // Compositor's record of this surface while it holds the keyboard.
    property var keyboardRelease: null

    Component.onCompleted: {
        glassMaterial = glassMaterial;
        reportPlace();
        if (exclusiveKeyboard) keyboardRelease = Compositor.keyboardLayer(WlrLayershell.namespace);
    }
    // The release stays with the destruction, which every way out reaches.
    // The host unmaps the surface before it drops it, so the release
    // follows the unmap, and Compositor's reveal reads the state after it.
    Component.onDestruction: if (keyboardRelease !== null) keyboardRelease()

    // Take the surface off the screen ahead of its teardown. Quickshell
    // hides a layer surface's Qt window when `visible` goes false and
    // deletes that window on a later turn of the event loop
    // (WlrLayershell::deleteOnInvisible and
    // ProxyWindowBase::setVisibleDirect, src/window/proxywindow.cpp). A
    // surface left to its destruction stays mapped through scene graph
    // teardown, delaying the visible close.
    function unmap() {
        leaving = true;
        visible = false;
    }

    function remap() {
        if (glassMaterial === wantsMaterial || leaving) return;
        const shown = visible;
        visible = false;
        glassMaterial = wantsMaterial;
        if (keyboardRelease !== null) {
            keyboardRelease();
            keyboardRelease = Compositor.keyboardLayer(WlrLayershell.namespace);
        }
        if (shown) Qt.callLater(() => {
            if (!win.leaving) win.visible = true;
        });
    }

    function focusInitial() {
        slot.focusInitial();
    }

    // keyboard-path: Escape closes the summon through the slot below
    // pointer-cursor-exempt: a press here is a press beside the open summon, not a control
    MouseArea {
        anchors.fill: parent
        enabled: win.catches
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            if (!sized.contains(mapToItem(sized, mouse.x, mouse.y)))
                win.dismissed();
        }
    }

    // A Hyprland focus grab would see a press on any screen, but Hyprland
    // keeps one seat grab at a time: a popup the plugin opens with a grab
    // replaces it, and the replaced focus grab sends `cleared` (Hyprland
    // v0.56.2 CXDGShellProtocol::addOrStartGrab, CSeatManager::setGrab,
    // CFocusGrab's onEnd), which would close the surface as its popup
    // opens. Hyprland v0.57.0 mouseMoveUnified hit-tests the pointer's
    // monitor's layers (InputManager.cpp:435-446); Exclusive holds only the
    // keyboard. Catch every other-screen press on that screen instead of
    // relying on an item outside this window. WlrKeyboardFocus.None takes
    // no keyboard input (Quickshell 0.3.1 WlrKeyboardFocus reference).
    // The catcher keeps this surface's layer and reserved space.
    readonly property bool otherScreenPress: exclusiveKeyboard && slot.instance !== null && typeof slot.instance.pressedOnOtherScreen === "function"
    readonly property var otherScreens: catches || otherScreenPress ? Quickshell.screens.filter(s => s !== win.screen) : []
    Variants {
        model: win.otherScreens

        PanelWindow {
            required property var modelData
            screen: modelData
            // Quickshell.screens drops a removed screen before Qt moves its
            // windows to another screen and Variants deletes this one on a
            // later turn; hidden first, it is never remapped there
            // (BarHost).
            visible: win.visible && Quickshell.screens.indexOf(modelData) !== -1
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: win.exclusionMode
            exclusiveZone: 0
            color: "transparent"
            WlrLayershell.namespace: "vgs:" + win.kind + "-outside"
            WlrLayershell.layer: win.shellLayer
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

            // keyboard-path: Escape closes the summon on its own screen
            // pointer-cursor-exempt: a press here is a press beside the open summon, not a control
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onPressed: {
                    if (win.catches) win.dismissed();
                    else if (win.otherScreenPress) slot.instance.pressedOnOtherScreen();
                }
            }
        }
    }

    // The plugin's box: its height follows the plugin's through
    // SurfaceHeight, so a content change animates; the layer surface itself
    // covers the screen and never resizes.
    SurfaceHeight {
        id: sized
        // The room inside the margins; a plugin larger than it is laid out
        // at the room's size.
        readonly property real roomWidth: Math.max(1, win.width - win.place.margins.left - win.place.margins.right)
        readonly property real roomHeight: Math.max(1, win.height - win.place.margins.top - win.place.margins.bottom)
        width: !win.catches ? win.width : slot.instance ? Math.max(1, Math.min(slot.instance.implicitWidth, roomWidth)) : 1
        target: !win.catches ? win.height : slot.instance ? Math.max(1, Math.min(slot.instance.implicitHeight, roomHeight)) : 1
        x: !win.catches ? 0 : win.place.anchors.left === win.place.anchors.right ? Math.round((win.width - width) / 2) : win.place.anchors.left ? win.place.margins.left : win.width - width - win.place.margins.right
        y: !win.catches ? 0 : win.place.anchors.top === win.place.anchors.bottom ? Math.round((win.height - height) / 2) : win.place.anchors.top ? win.place.margins.top : win.height - height - win.place.margins.bottom

        PluginSlot {
            id: slot
            // SummonHost hands a dropped entry's surface no request again.
            listed: win.request !== undefined
            kind: win.kind
            pluginId: win.pluginId
            hostKey: win.kind
            settingsPage: Registry.settingsPageOf(win.kind, win.pluginId)
            screen: win.screen
            closeOnUnload: true
            focus: true
            anchors.fill: parent
            Keys.onEscapePressed: win.dismissed()
            onBuilt: instance => win.built(instance)
            onBuildFailed: key => win.dismissed()
        }
    }
}
