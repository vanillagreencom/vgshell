import QtQuick
import qs.Commons
import qs.Ui

// Windows pane: corner radius, border width and shadows. The corner radius
// and the border width come from the theme until changed. The radius is one base:
// windows take it, flyouts and cards three quarters of it and grouped
// window tabs half of it (ThemeLogic.APPEARANCE_RATIOS). Both map to a
// Hyprland option, so each row also offers the user's own Hyprland value.
// Each slider runs between the bounds the `appearance` capability lends for
// its value, the judge's own. Glass is the Glass page's (vgs.glass).
FocusScope {
    id: root

    property var shell: null
    property var failedSave: null
    readonly property var appearance: shell === null ? null : shell.appearance
    readonly property Item initialFocus: radius.slider

    function open(payloadJson) {}
    function close() {}
    function answer(key, reply) {
        failedSave = Reply.saveRefusal(key, reply);
        if (reply !== "ok") console.warn("windows: appearance " + reply);
    }
    function openSettingsFile() {
        const save = failedSave;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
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

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        SectionHeader {
            width: parent.width
            text: "Shape"
        }

        GroupList {
            width: parent.width
            rowStyle: "settings"

            ValueSourceRow {
                id: radiusRow
                width: parent.width
                label: "Corner radius"
                refusal: root.failedSave?.key === "windowRadius" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                themeOffered: true
                source: root.sourceOf("windowRadius")
                themeValue: root.themeOf("windowRadius")
                userValue: root.valueOf("windowRadius")
                hyprland: root.shell === null ? null : root.shell.hyprland
                path: root.pathOf("windowRadius")
                formatValue: value => value + " px"
                onUseHyprlandValue: root.answer("windowRadius", root.shell.appearance.set("windowRadius", "hyprland"))
                onUseThemeValue: root.answer("windowRadius", root.shell.appearance.unset("windowRadius"))
                onOpenHyprlandConfig: root.openHyprlandConfig()
                SavedSlider {
                    id: radius
                    from: root.boundOf("windowRadius", "min")
                    to: root.boundOf("windowRadius", "max")
                    formatValue: value => Math.round(value) + " px"
                    shown: radiusRow.shownValue === undefined ? 0 : radiusRow.shownValue
                    onSaved: value => root.answer("windowRadius", root.shell.appearance.set("windowRadius", Math.round(value)))
                }
            }

            ValueSourceRow {
                id: borderRow
                width: parent.width
                label: "Border width"
                refusal: root.failedSave?.key === "borderWidth" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                themeOffered: true
                source: root.sourceOf("borderWidth")
                themeValue: root.themeOf("borderWidth")
                userValue: root.valueOf("borderWidth")
                hyprland: root.shell === null ? null : root.shell.hyprland
                path: root.pathOf("borderWidth")
                formatValue: value => value + " px"
                onUseHyprlandValue: root.answer("borderWidth", root.shell.appearance.set("borderWidth", "hyprland"))
                onUseThemeValue: root.answer("borderWidth", root.shell.appearance.unset("borderWidth"))
                onOpenHyprlandConfig: root.openHyprlandConfig()
                info: "Use Hyprland value also brings back the border colours of " + PageReference.fileReference("your Hyprland config", "hypr/hyprland.lua") + "."
                onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                SavedSlider {
                    from: root.boundOf("borderWidth", "min")
                    to: root.boundOf("borderWidth", "max")
                    formatValue: value => Math.round(value) + " px"
                    shown: borderRow.shownValue === undefined ? 0 : borderRow.shownValue
                    onSaved: value => root.answer("borderWidth", root.shell.appearance.set("borderWidth", Math.round(value)))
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
            failedSave: root.failedSave
            onSaved: (key, reply) => root.answer(key, reply)
            onRefusalActivated: root.openSettingsFile()
        }
    }
}
