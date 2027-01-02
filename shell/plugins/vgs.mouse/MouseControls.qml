import QtQuick
import qs.Commons
import qs.Ui
import "MouseLogic.js" as Logic

Column {
    id: root

    property var shell: null
    property bool compact: false
    property string problem: ""
    property var failedSave: null
    readonly property var devices: shell === null ? null : shell.hyprland.devices
    readonly property var optionPaths: shell === null ? ({}) : shell.manifest.hyprland.options
    readonly property bool hasTouchpad: Logic.hasTouchpad(devices)
    readonly property bool touchpadShown: shell !== null && (devices === null || hasTouchpad)
    readonly property Item firstFocus: pointerSpeed.slider

    width: parent ? parent.width : implicitWidth
    spacing: Theme.stack.group

    function saveReply(key, reply) {
        failedSave = Reply.saveRefusal(key, reply);
        if (reply !== "ok") console.warn("mouse: configure " + reply);
        return reply;
    }

    function setValue(key, value) {
        return saveReply(key, shell.configure.set(key, value));
    }

    // Stop setting KEY, so the user's own Hyprland value applies again.
    function useHyprlandValue(key) {
        saveReply(key, shell.configure.unset(key));
    }

    function openSettingsFile() {
        const save = failedSave;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }

    function openHyprlandConfig() {
        const answer = shell.tui.edit("hypr/hyprland.lua");
        if (answer !== "ok") console.warn("mouse: edit " + answer);
    }

    // The row of one setting: Hyprland's own value while VGS sets none, so
    // the row reads the user's own after Use Hyprland value, else the
    // setting's.
    component MouseRow: ValueSourceRow {
        property string setting: ""

        width: parent.width
        hyprland: root.shell === null ? null : root.shell.hyprland
        path: root.optionPaths[setting] || ""
        source: hyprlandValue !== undefined ? "hyprland" : "user"
        userValue: root.shell === null ? undefined : root.shell.settings[setting]
        formatValue: value => Logic.valueText(setting, value)
        refusal: root.failedSave?.key === setting ? root.failedSave : null
        onRefusalActivated: root.openSettingsFile()
        onUseHyprlandValue: root.useHyprlandValue(setting)
        onOpenHyprlandConfig: root.openHyprlandConfig()
    }

    component PaneRow: Loader {
        width: parent.width
        active: !root.compact
        visible: active
        default property Component row: null
        sourceComponent: row
    }

    SectionHeader {
        width: parent.width
        visible: !root.compact
        text: "Pointer"
    }

    GroupList {
        width: parent.width
        rowStyle: "settings"

        MouseRow {
            id: sensitivitySource
            setting: "sensitivity"
            label: "Pointer speed"
            SavedSlider {
                id: pointerSpeed
                from: -1
                to: 1
                stepSize: 0.05
                shown: sensitivitySource.shownValue ?? 0
                formatValue: value => Logic.pointerSpeedText(value)
                onSaved: value => root.setValue("sensitivity", value)
            }
        }

        MouseRow {
            id: accelProfileSource
            setting: "accelProfile"
            label: "Acceleration"
            info: root.shell === null ? "" : root.shell.manifest.schema.accelProfile.info
            Select {
                model: ["Adaptive", "Flat"]
                currentIndex: root.shell === null ? 0 : Logic.profileIndex(accelProfileSource.shownValue)
                onActivated: index => root.setValue("accelProfile", Logic.profileAt(index))
            }
        }

        MouseRow {
            id: naturalScrollSource
            setting: "naturalScroll"
            label: "Natural scroll"
            Switch {
                size: "sm"
                Accessible.name: "Natural scroll"
                checked: root.shell !== null && naturalScrollSource.shownValue === true
                onToggled: {
                    const wanted = checked;
                    checked = Qt.binding(() => root.shell !== null && naturalScrollSource.shownValue === true);
                    root.setValue("naturalScroll", wanted);
                }
            }
        }

        PaneRow {
            MouseRow {
                id: leftHandedSource
                setting: "leftHanded"
                label: "Left-handed"
                Switch {
                    size: "sm"
                    Accessible.name: "Left-handed"
                    checked: root.shell !== null && leftHandedSource.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.shell !== null && leftHandedSource.shownValue === true);
                        root.setValue("leftHanded", wanted);
                    }
                }
            }
        }

        PaneRow {
            MouseRow {
                id: scrollFactorSource
                setting: "scrollFactor"
                label: "Scroll speed"
                SavedSlider {
                    from: 0
                    to: 2
                    stepSize: 0.05
                    shown: scrollFactorSource.shownValue ?? 1
                    formatValue: value => Logic.factorText(value)
                    onSaved: value => root.setValue("scrollFactor", value)
                }
            }
        }
    }

    SectionHeader {
        visible: root.touchpadShown && !root.compact
        width: parent.width
        text: "Touchpad"
    }

    Label {
        visible: root.touchpadShown && root.devices === null
        width: parent.width
        role: "hint"
        text: "Could not check for a touchpad."
        wrapMode: Text.Wrap
    }

    GroupList {
        visible: root.touchpadShown
        width: parent.width
        rowStyle: "settings"

        MouseRow {
            setting: "touchpadEnabled"
            label: "Touchpad"
            Switch {
                size: "sm"
                Accessible.name: "Touchpad"
                checked: root.shell !== null && root.shell.settings.touchpadEnabled === true
                onToggled: {
                    const wanted = checked;
                    checked = Qt.binding(() => root.shell !== null && root.shell.settings.touchpadEnabled === true);
                    root.setValue("touchpadEnabled", wanted);
                }
            }
        }

        PaneRow {
            MouseRow {
                id: tapToClickSource
                setting: "tapToClick"
                label: "Tap to click"
                Switch {
                    size: "sm"
                    Accessible.name: "Tap to click"
                    checked: root.shell !== null && tapToClickSource.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.shell !== null && tapToClickSource.shownValue === true);
                        root.setValue("tapToClick", wanted);
                    }
                }
            }
        }

        PaneRow {
            MouseRow {
                id: touchpadNaturalScrollSource
                setting: "touchpadNaturalScroll"
                label: "Natural scroll"
                Switch {
                    size: "sm"
                    Accessible.name: "Touchpad natural scroll"
                    checked: root.shell !== null && touchpadNaturalScrollSource.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.shell !== null && touchpadNaturalScrollSource.shownValue === true);
                        root.setValue("touchpadNaturalScroll", wanted);
                    }
                }
            }
        }

        PaneRow {
            MouseRow {
                id: disableWhileTypingSource
                setting: "disableWhileTyping"
                label: "Disable while typing"
                Switch {
                    size: "sm"
                    Accessible.name: "Disable while typing"
                    checked: root.shell !== null && disableWhileTypingSource.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.shell !== null && disableWhileTypingSource.shownValue === true);
                        root.setValue("disableWhileTyping", wanted);
                    }
                }
            }
        }

        PaneRow {
            MouseRow {
                id: clickMethodSource
                setting: "clickMethod"
                label: "Two-finger right-click"
                Switch {
                    size: "sm"
                    Accessible.name: "Two-finger right-click"
                    checked: root.shell !== null && clickMethodSource.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.shell !== null && clickMethodSource.shownValue === true);
                        root.setValue("clickMethod", wanted);
                    }
                }
            }
        }

        PaneRow {
            MouseRow {
                id: touchpadScrollFactorSource
                setting: "touchpadScrollFactor"
                label: "Scroll speed"
                SavedSlider {
                    from: 0
                    to: 2
                    stepSize: 0.05
                    shown: touchpadScrollFactorSource.shownValue ?? 1
                    formatValue: value => Logic.factorText(value)
                    onSaved: value => root.setValue("touchpadScrollFactor", value)
                }
            }
        }
    }

    LinkText {
        visible: root.problem !== ""
        width: parent.width
        role: "hint"
        color: Theme.color.danger
        text: root.problem
        wrapMode: Text.Wrap
        onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
    }
}
