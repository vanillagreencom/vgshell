import QtQuick
import qs.Commons
import qs.Ui
import "Steps.js" as Steps

// One tool of a plugin's Tools list on Details, drawn from one entry of its
// manager row's `requirements` (PluginLogic.requirementRows): the tool's
// title, what it is for, and its state from the last scan in plain text.
// Settings holds the action that installs it.
Field {
    id: row

    // One entry of a manager row's `requirements`.
    required property var requirement

    label: row.requirement.title
    inline: true
    marksHelp: false
    hint: row.requirement.reason || row.requirement.purpose
    Label { role: "value"; text: Steps.TOOL_WORDS[row.requirement.state] }
}
