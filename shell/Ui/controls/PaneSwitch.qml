import QtQuick

// One switch a Pane draws in its title row, named in the Pane's
// `switches`. The entry holds what the plugin decides: the switch's name,
// whether it shows, its state, whether it is enabled or locked with a
// reason and an unlock step, and the action `toggled` runs. The Pane
// draws every entry the same way, so a plugin places no control of its
// own beside a header switch. The pane sets `control` to the Switch it
// draws while the entry shows in a title row, null otherwise, so a plugin
// can give it the keyboard first. `objectName` names the drawn Switch.
QtObject {
    property Item control: null
    property string name: ""
    property bool shown: true
    property bool checked: false
    property bool enabled: true
    property string disabledReason: ""
    property var unlock: null
    signal toggled(bool checked)
}
