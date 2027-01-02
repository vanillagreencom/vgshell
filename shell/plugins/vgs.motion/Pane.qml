import QtQuick
import qs.Commons
import qs.Ui

// Motion pane: one motion choice over the theme, Motion, Style and Speed,
// each Set by theme until the user changes it, for the shell and for the
// windows Hyprland moves. Window animations is the one split (D054):
// Hyprland has a source the shell lacks, the user's own animations in
// their Hyprland config, which VGS keeps until the user turns it on. The
// styles and the speed's bounds are the ones the `appearance` capability
// lends, the judge's own; the pane holds their names alone.
FocusScope {
    id: root

    property var shell: null
    property var failedSave: null
    readonly property var appearance: shell === null ? null : shell.appearance
    readonly property var styles: appearance === null ? [] : appearance.keys.motionStyle.options
    readonly property var styleNames: ({ smooth: "Smooth", snappy: "Snappy", none: "None" })
    readonly property Item initialFocus: motionSwitch

    function open(payloadJson) {}
    function close() {}

    function answer(key, reply) {
        failedSave = Reply.saveRefusal(key, reply);
        if (reply !== "ok") console.warn("motion: appearance " + reply);
    }
    function openSettingsFile() {
        const save = failedSave;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }

    function openHyprlandConfig() {
        const reply = shell.tui.edit("hypr/hyprland.lua");
        if (reply !== "ok") console.warn("motion: edit " + reply);
    }

    function speedText(value) {
        return Number(value).toFixed(2) + "×";
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    // Where Appearance value KEY comes from, the theme's value and the
    // user's, as the `appearance` capability lends them.
    function sourceOf(key) { return appearance === null ? "theme" : appearance.sources[key]; }
    function themeOf(key) { return appearance === null ? undefined : appearance.theme[key]; }
    function valueOf(key) { return appearance === null ? undefined : appearance.values[key]; }

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        GroupList {
            width: parent.width
            rowStyle: "settings"

            ValueSourceRow {
                id: motionRow
                width: parent.width
                label: "Animations"
                refusal: root.failedSave?.key === "motion" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                themeOffered: true
                source: root.sourceOf("motion")
                themeValue: root.themeOf("motion")
                userValue: root.valueOf("motion")
                onUseThemeValue: root.answer("motion", root.shell.appearance.unset("motion"))
                formatValue: value => value === true ? "on" : "off"
                Switch {
                    id: motionSwitch
                    size: "sm"
                    Accessible.name: "Animations"
                    checked: motionRow.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => motionRow.shownValue === true);
                        root.answer("motion", root.shell.appearance.set("motion", wanted));
                    }
                }
            }

            ValueSourceRow {
                id: styleRow
                width: parent.width
                label: "Style"
                refusal: root.failedSave?.key === "motionStyle" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                themeOffered: true
                source: root.sourceOf("motionStyle")
                themeValue: root.themeOf("motionStyle")
                userValue: root.valueOf("motionStyle")
                onUseThemeValue: root.answer("motionStyle", root.shell.appearance.unset("motionStyle"))
                formatValue: value => root.styleNames[value] || String(value)
                Select {
                    model: root.styles.map(style => root.styleNames[style] || style)
                    currentIndex: root.styles.indexOf(styleRow.shownValue)
                    onActivated: index => root.answer("motionStyle", root.shell.appearance.set("motionStyle", root.styles[index]))
                }
            }

            ValueSourceRow {
                id: speedRow
                width: parent.width
                label: "Speed"
                refusal: root.failedSave?.key === "motionSpeed" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                themeOffered: true
                source: root.sourceOf("motionSpeed")
                themeValue: root.themeOf("motionSpeed")
                userValue: root.valueOf("motionSpeed")
                onUseThemeValue: root.answer("motionSpeed", root.shell.appearance.unset("motionSpeed"))
                formatValue: value => root.speedText(value)
                SavedSlider {
                    from: root.appearance === null ? 1 : root.appearance.keys.motionSpeed.min
                    to: root.appearance === null ? 1 : root.appearance.keys.motionSpeed.max
                    stepSize: 0.25
                    formatValue: value => root.speedText(value)
                    shown: speedRow.shownValue === undefined ? 1 : speedRow.shownValue
                    onSaved: value => root.answer("motionSpeed", root.shell.appearance.set("motionSpeed", value))
                }
            }

            ValueSourceRow {
                id: windowsRow
                width: parent.width
                label: "Window animations"
                refusal: root.failedSave?.key === "windowAnimations" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                info: "Windows open, close and move in the style and at the speed set here. Turn this off to use the animations in " + PageReference.fileReference("your own Hyprland config", "hypr/hyprland.lua") + "."
                onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                source: root.appearance === null ? "hyprland" : root.sourceOf("windowAnimations")
                userValue: true
                hyprland: root.shell === null ? null : root.shell.hyprland
                path: root.appearance === null ? "" : root.appearance.keys.windowAnimations.hyprland
                formatValue: value => value === true ? "on" : "off"
                onUseHyprlandValue: root.answer("windowAnimations", root.shell.appearance.unset("windowAnimations"))
                onOpenHyprlandConfig: root.openHyprlandConfig()
                Switch {
                    size: "sm"
                    Accessible.name: windowsRow.label
                    checked: windowsRow.source === "user"
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => windowsRow.source === "user");
                        root.answer("windowAnimations", wanted ? root.shell.appearance.set("windowAnimations", true) : root.shell.appearance.unset("windowAnimations"));
                    }
                }
            }
        }
    }
}
