import QtQuick
import qs.Commons
import qs.Ui

GroupList {
    id: root

    required property var shell
    readonly property var declaration: shell === null ? ({}) : shell.manifest.hyprland.shadows
    readonly property string mode: shell === null ? "" : shell.settings[declaration.mode]
    signal saved(string key, string reply)
    signal refusalActivated()
    property var failedSave: null

    rowStyle: "settings"

    component SourceSwitch: FormRow {
        id: row

        required property string onMode
        required property string offMode
        width: parent === null ? 0 : parent.width
        refusal: root.failedSave?.key === onMode ? root.failedSave : null
        onRefusalActivated: root.refusalActivated()

        Switch {
            size: "sm"
            Accessible.name: row.label
            checked: root.mode === row.onMode
            onToggled: {
                const next = checked ? row.onMode : row.offMode;
                checked = Qt.binding(() => root.mode === row.onMode);
                root.saved(row.onMode, root.shell.configure.set(root.declaration.mode, next));
            }
        }
    }

    SourceSwitch {
        label: "Use theme shadows"
        visible: root.shell !== null
        onMode: "theme"
        offMode: "custom"
    }

    SourceSwitch {
        label: "Set shadows here"
        info: "These settings replace the shadows of your Hyprland config."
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
            property string validationProblem: ""
            readonly property var refusal: root.failedSave?.key === key ? root.failedSave : null
            problem: validationProblem !== "" ? validationProblem : refusal === null ? ""
                : refusal.message + (refusal.action === "" ? "" : " " + Reply.settingsFileReference().reference)
            onOpenPage: (page, tab) => {
                if (refusal !== null && refusal.action !== "" && page === Reply.settingsFileReference().page) root.refusalActivated();
                else root.shell.surfaces.openPage(page, tab);
            }

            onApply: next => {
                if ((key === root.declaration.range || key === root.declaration.render_power) && !Number.isInteger(next)) {
                    editor.validationProblem = "Enter a whole number.";
                    return;
                }
                if (spec.type === "string" && next !== "" && !/^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(next)) {
                    editor.validationProblem = "Enter a hex colour such as #000000 or #00000080.";
                    return;
                }
                editor.validationProblem = "";
                root.saved(key, root.shell.configure.set(key, next));
            }
        }
    }
}
