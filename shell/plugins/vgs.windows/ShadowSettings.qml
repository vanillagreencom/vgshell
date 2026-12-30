import QtQuick
import qs.Commons
import qs.Ui

GroupList {
    id: root

    required property var shell
    readonly property var declaration: shell === null ? ({}) : shell.manifest.hyprland.shadows
    readonly property string mode: shell === null ? "" : shell.settings[declaration.mode]
    signal saved(string reply)

    boxed: true
    padsRows: true

    component SourceSwitch: FormRow {
        id: row

        required property string onMode
        required property string offMode
        width: parent === null ? 0 : parent.width

        Switch {
            size: "sm"
            Accessible.name: row.label
            checked: root.mode === row.onMode
            onToggled: {
                const next = checked ? row.onMode : row.offMode;
                checked = Qt.binding(() => root.mode === row.onMode);
                root.saved(root.shell.configure.set(root.declaration.mode, next));
            }
        }
    }

    SourceSwitch {
        label: "Use theme default"
        visible: root.shell !== null
        onMode: "theme"
        offMode: "custom"
    }

    SourceSwitch {
        label: "Override Hyprland shadows"
        info: "Off keeps the shadows from your Hyprland config, even when VGlass is on."
        visible: root.mode === "custom" || root.mode === "hyprland"
        onMode: "custom"
        offMode: "hyprland"
    }

    Repeater {
        model: root.mode === "custom" ? Object.keys(root.declaration)
              .filter(field => field !== "mode").map(field => root.declaration[field]) : []

        SettingField {
            id: editor

            required property string modelData
            width: parent === null ? 0 : parent.width
            pluginId: root.shell.manifest.id
            key: modelData
            spec: root.shell.manifest.schema[key]
            value: root.shell.settings[key]

            onApply: next => {
                if ((key === root.declaration.range || key === root.declaration.render_power) && !Number.isInteger(next)) {
                    editor.problem = "Enter a whole number.";
                    return;
                }
                if (spec.type === "string" && next !== "" && !/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(next)) {
                    editor.problem = "Enter a hex colour such as #000000 or #00000080.";
                    return;
                }
                editor.problem = "";
                root.saved(root.shell.configure.set(key, next));
            }
        }
    }
}
