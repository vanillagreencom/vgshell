import QtQuick
import qs.Commons
import qs.Ui

// Windows pane: the corner radius and the border width over the theme, each
// Set by theme until the user moves it, and VGlass. The corner radius is one
// base: windows take it, flyouts and cards three quarters of it and grouped
// window tabs half of it (ThemeLogic.APPEARANCE_RATIOS). Both map to a Hyprland
// option, so each row also offers the user's own Hyprland value. Each
// slider runs between the bounds the `appearance` capability lends for its
// value, the judge's own. VGlass is on or off for every glass surface, or each surface's
// own choice, Hyprland's windows being one such surface; the Windows switch
// shows the state Theme.glassOn gives them, and the Glow switch, open only
// while that state is on, adds a glow to the focused window.
FocusScope {
    id: root

    property var shell: null
    property string problem: ""
    readonly property var appearance: shell === null ? null : shell.appearance
    readonly property var layerGlass: shell === null ? null : shell.hyprland.layerGlass
    readonly property bool layerGlassBusy: layerGlass !== null && layerGlass.operation.phase !== "idle"
    readonly property bool layerGlassWaiting: layerGlass !== null && layerGlass.operation.phase === "verifying"
        && layerGlass.observed.kind === "shaders-pending"
    readonly property string layerGlassProblem: layerGlass === null ? "" : layerGlass.operation.reason !== ""
        ? layerGlass.operation.reason : ["eligible", "not-loaded", "checking"].indexOf(layerGlass.observed.kind) === -1
            ? layerGlass.observed.reason : ""
    readonly property bool layerGlassRecovery: layerGlass !== null && (layerGlassBusy || layerGlassProblem !== ""
        || (layerGlass.requested && (layerGlass.observed.stale || layerGlass.observed.kind !== "eligible"))
        || (layerGlass.observed.loaded === true && !layerGlass.requested))
    readonly property Item initialFocus: radius.slider

    function open(payloadJson) {}
    function close() {}
    onShellChanged: if (shell !== null) shell.hyprland.refreshLayerGlass()

    function chooseLayerGlass(enabled, rebuild) {
        const done = result => { if (!result.ok) console.warn("windows: layer-glass " + result.reason); };
        const reply = rebuild ? shell.appearance.rebuildLayerGlass("layer-glass", "layer-glass-control", done)
            : shell.appearance.chooseLayerGlass(enabled, "layer-glass", "layer-glass-control", done);
        if (reply !== "ok") console.warn("windows: layer-glass " + reply);
    }

    function answer(reply) {
        problem = reply === "ok" ? "" : "VGS could not save this setting.";
        if (reply !== "ok") console.warn("windows: appearance " + reply);
    }

    function openHyprlandConfig() {
        const reply = shell.tui.edit("hypr/hyprland.lua");
        if (reply !== "ok") console.warn("windows: edit " + reply);
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    // Where Appearance value KEY comes from, the theme's value and the
    // user's, as the `appearance` capability lends them.
    function sourceOf(key) { return appearance === null ? "theme" : appearance.sources[key]; }
    function themeOf(key) { return appearance === null ? 0 : appearance.theme[key]; }
    function valueOf(key) { return appearance === null ? undefined : appearance.values[key]; }
    function pathOf(key) { return appearance === null ? "" : appearance.keys[key].hyprland; }
    function boundOf(key, bound) { return appearance === null ? 0 : appearance.keys[key][bound]; }

    // The VGlass choices, in the order the select lists them: unset first.
    readonly property var glassChoices: [
        { label: "Each surface decides", value: undefined },
        { label: "On for every glass surface", value: "on" },
        { label: "Off for every glass surface", value: "off" }
    ]
    readonly property bool surfacesDecide: valueOf("glass") === undefined

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        SectionHeader {
            width: parent.width
            text: "Shape"
        }

        Column {
            width: parent.width
            spacing: Theme.stack.row

            ValueSourceRow {
                id: radiusRow
                width: parent.width
                label: "Corner radius"
                themeOffered: true
                source: root.sourceOf("windowRadius")
                themeValue: root.themeOf("windowRadius")
                userValue: root.valueOf("windowRadius")
                hyprland: root.shell === null ? null : root.shell.hyprland
                path: root.pathOf("windowRadius")
                formatValue: value => value + " px"
                onUseHyprlandValue: root.answer(root.shell.appearance.set("windowRadius", "hyprland"))
                onUseThemeValue: root.answer(root.shell.appearance.unset("windowRadius"))
                onOpenHyprlandConfig: root.openHyprlandConfig()
                info: "Windows use this radius.\nFlyouts and cards use three quarters of it.\nGrouped window tabs use half of it."
                SavedSlider {
                    id: radius
                    from: root.boundOf("windowRadius", "min")
                    to: root.boundOf("windowRadius", "max")
                    formatValue: value => Math.round(value) + " px"
                    shown: radiusRow.shownValue === undefined ? 0 : radiusRow.shownValue
                    onSaved: value => root.answer(root.shell.appearance.set("windowRadius", Math.round(value)))
                }
            }

            ValueSourceRow {
                id: borderRow
                width: parent.width
                label: "Border width"
                themeOffered: true
                source: root.sourceOf("borderWidth")
                themeValue: root.themeOf("borderWidth")
                userValue: root.valueOf("borderWidth")
                hyprland: root.shell === null ? null : root.shell.hyprland
                path: root.pathOf("borderWidth")
                formatValue: value => value + " px"
                onUseHyprlandValue: root.answer(root.shell.appearance.set("borderWidth", "hyprland"))
                onUseThemeValue: root.answer(root.shell.appearance.unset("borderWidth"))
                onOpenHyprlandConfig: root.openHyprlandConfig()
                info: "Use my Hyprland value also keeps the border colours from " + PageReference.fileReference("your Hyprland config", "hypr/hyprland.lua") + "."
                onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                SavedSlider {
                    from: root.boundOf("borderWidth", "min")
                    to: root.boundOf("borderWidth", "max")
                    formatValue: value => Math.round(value) + " px"
                    shown: borderRow.shownValue === undefined ? 0 : borderRow.shownValue
                    onSaved: value => root.answer(root.shell.appearance.set("borderWidth", Math.round(value)))
                }
            }
        }

        SectionHeader {
            width: parent.width
            text: "Shadows"
        }

        ShadowSettings {
            width: parent.width
            shell: root.shell
            onSaved: reply => root.answer(reply)
        }

        SectionHeader {
            width: parent.width
            text: "Glass"
        }

        Column {
            width: parent.width
            spacing: Theme.stack.row

            FormRow {
                width: parent.width
                label: "VGlass"
                info: "VGlass controls the launcher, notifications and windows.\n\"Each surface decides\" uses each surface's own VGlass setting.\nThe launcher and notifications use glass by default.\n\"On for every glass surface\" or \"Off for every glass surface\" changes all of them."
                Select {
                    Accessible.name: "VGlass"
                    model: root.glassChoices
                    textRole: "label"
                    currentIndex: root.glassChoices.findIndex(choice => choice.value === root.valueOf("glass"))
                    onActivated: index => {
                        const wanted = root.glassChoices[index].value;
                        currentIndex = Qt.binding(() => root.glassChoices.findIndex(choice => choice.value === root.valueOf("glass")));
                        root.answer(wanted === undefined ? root.shell.appearance.unset("glass") : root.shell.appearance.set("glass", wanted));
                    }
                }
            }

            FormRow {
                width: parent.width
                label: "Windows"
                info: "On adds blur and transparency to windows. It also adds a shadow when Shadows uses the theme default.\nOff keeps blur and opacity from " + PageReference.fileReference("your own Hyprland config", "hypr/hyprland.lua") + ".\nThe VGlass choice controls this unless it is set to Each surface decides."
                onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                Switch {
                    size: "sm"
                    Accessible.name: "Windows"
                    enabled: root.surfacesDecide
                    checked: Theme.glassOn(root.valueOf("windowGlass") === true)
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => Theme.glassOn(root.valueOf("windowGlass") === true));
                        root.answer(wanted ? root.shell.appearance.set("windowGlass", true) : root.shell.appearance.unset("windowGlass"));
                    }
                }
            }

            FormRow {
                width: parent.width
                label: "Glow"
                info: "On adds a glow inside the focused window in your theme's colours when Windows glass is on.\nOff keeps the glow from " + PageReference.fileReference("your own Hyprland config", "hypr/hyprland.lua") + "."
                onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                Switch {
                    size: "sm"
                    Accessible.name: "Glow"
                    enabled: Theme.glassOn(root.valueOf("windowGlass") === true)
                    checked: root.valueOf("windowGlow") === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.valueOf("windowGlow") === true);
                        root.answer(wanted ? root.shell.appearance.set("windowGlow", true) : root.shell.appearance.unset("windowGlow"));
                    }
                }
            }

            FormRow {
                width: parent.width
                label: "Layer glass"
                info: "Adds glass to VGS panels separately from VGlass.\nTurning it on offers to install hyprglass."
                Switch {
                    size: "sm"
                    Accessible.name: "Layer glass"
                    disabledReason: root.layerGlassBusy && !root.layerGlassWaiting ? "Finish the current layer-glass request first." : ""
                    checked: root.layerGlass !== null && (root.layerGlass.requested || root.layerGlassWaiting)
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.layerGlass !== null && (root.layerGlass.requested || root.layerGlassWaiting));
                        root.chooseLayerGlass(wanted, false);
                    }
                }
            }

            FormRow {
                visible: root.layerGlassRecovery
                width: parent.width
                label: "Status"
                Label {
                    width: parent.width
                    text: root.layerGlassWaiting ? "Waiting for a panel" : root.layerGlassBusy ? "Working…" : root.layerGlass === null || root.layerGlass.observed.stale
                        ? "Checking…" : root.layerGlass.observed.kind === "eligible" ? "On"
                            : root.layerGlass.observed.kind === "not-loaded" ? "Off" : "Needs attention"
                }
            }

            FormRow {
                visible: root.layerGlassRecovery
                width: parent.width
                label: ""
                RowActions {
                    width: parent.width
                    RowAction {
                        text: "Check again"
                        disabledReason: root.layerGlassBusy && !root.layerGlassWaiting ? "Finish the current layer-glass request first." : ""
                        onClicked: root.shell.hyprland.refreshLayerGlass()
                    }
                    RowAction {
                        visible: root.layerGlass !== null && (root.layerGlass.requested || root.layerGlass.observed.loaded === true)
                            && root.layerGlass.observed.kind !== "eligible"
                        text: "Rebuild"
                        disabledReason: root.layerGlassBusy ? "Finish the current layer-glass request first." : ""
                        onClicked: root.chooseLayerGlass(true, true)
                    }
                    RowAction {
                        visible: root.layerGlass !== null && root.layerGlass.observed.loaded === true && !root.layerGlass.requested
                        text: "Turn off"
                        disabledReason: root.layerGlassBusy && !root.layerGlassWaiting ? "Finish the current layer-glass request first." : ""
                        onClicked: root.chooseLayerGlass(false, false)
                    }
                }
            }

            Callout {
                level: "raised"
                visible: root.layerGlassProblem !== ""
                width: parent.width
                tone: root.layerGlass !== null && root.layerGlass.operation.reason === "" && root.layerGlass.observed.kind === "shaders-pending" ? "info" : "danger"
                text: root.layerGlassProblem
                plain: true
            }
        }

        Label {
            visible: root.problem !== ""
            width: parent.width
            role: "hint"
            color: Theme.color.danger
            text: root.problem
            wrapMode: Text.Wrap
        }
    }
}
