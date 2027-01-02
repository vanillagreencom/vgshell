import QtQuick
import qs.Commons
import qs.Ui

// The Agent Debug window's Diagnose draft: a failure another plugin handed
// over, such as a failed sync job from Local Sync, as the facts the agent
// will get, with Run, which opens the chosen agent, and Cancel. With no
// agent set it also draws the Agent setting, as the Settings tab does, and
// saves the choice there. The service holds the draft and writes the
// setting; the draft asks it through the plugin's IPC.
// Recovery.qml shows it.
FocusScope {
    id: root
    property var shell: null
    property string problem: ""
    // The handed failure's facts and the chosen agent's name; facts null
    // while the service holds no draft.
    property var facts: null
    property string agent: ""
    // What the Agent setting offers, and whether the draft draws it: from
    // the first reading with no agent, so a choice stays in view.
    property var choices: []
    // Whether one of the choices can open now; with none, the field leads
    // to the plugin's page.
    property bool usable: false
    property bool choosing: false
    property string choiceProblem: ""
    readonly property var setting: shell === null ? null : shell.manifest.schema.agent
    readonly property var missing: shell === null ? null : shell.requirements.missing
    readonly property Item initialFocus: choosing ? agentSelect : run
    implicitHeight: layout.implicitHeight

    function open() {
        problem = "";
        choiceProblem = "";
        choosing = false;
        read();
    }
    // Read the draft the service holds.
    function read() {
        const reply = shell.ipc.call("draft", "");
        const unreadable = reply.indexOf("{") !== 0;
        const current = unreadable ? { facts: null, agent: "", choices: [], usable: false } : JSON.parse(reply);
        problem = unreadable ? "VGS could not read the draft. Close this window and try again."
            : current.facts === null ? "This diagnosis is no longer waiting. Close this window and ask again." : "";
        facts = current.facts;
        agent = current.agent;
        choices = current.choices;
        usable = current.usable;
        if (agent === "") choosing = true;
    }
    // An agent installed or set on the plugin's page while the draft waits
    // reaches it. The core hands the window and the service their new
    // values one after the other, so the draft asks once both hold them.
    onShellChanged: refresh()
    onMissingChanged: refresh()
    function refresh() {
        if (facts !== null) Qt.callLater(root.read);
    }
    function choose(name) {
        const reply = shell.ipc.call("draft-agent", name);
        problem = "";
        choiceProblem = reply === "ok" ? ""
            : reply === "refused: agent=not-offered" ? "This agent is no longer offered. Choose another agent."
            : Reply.line(reply);
        read();
    }
    // The window closed on this draft, or turned to another screen: the
    // service's draft goes, if it still holds one.
    function discard() {
        shell.ipc.call("draft-cancel", "");
    }
    // Run: the service opens the agent, or, when the saved message target
    // refused, the window turns to the recovery choice (`recovery`), which
    // stays shown.
    function runDraft() {
        const reply = shell.ipc.call("draft-run", "");
        if (reply === "ok") shell.surfaces.hide("window");
        else if (reply === "refused: draft=none") problem = "This diagnosis is no longer waiting. Close this window and ask again.";
        else if (reply === "refused: agent=none") problem = "No agent is set. Choose an agent in Agent Debug settings, then choose Run.";
        else if (reply === "busy" || reply.endsWith(" reason=busy")) problem = "A diagnosis is already open. Finish it, then choose Run again.";
        else if (reply.endsWith(" reason=busy-other")) problem = "Another window is using the terminal. Finish there, then choose Run again.";
        else if (reply.endsWith(" reason=launcher-missing")) problem = Reply.line(reply);
        else if (reply !== "recovery") problem = "VGS could not open the diagnosis. It could not tell why. Choose Run to try again.";
    }
    // The facts in the order the prompt names them (Diagnose.js).
    readonly property var rows: facts === null ? [] : facts.kind === "jarvis" ? [
        { label: "Error", value: facts.title },
        { label: "Cause", value: facts.cause }
    ].filter(row => row.value !== "") : [
        { label: "Job", value: facts.unit },
        { label: "Name", value: facts.name },
        { label: "Copies with", value: facts.engine },
        { label: "From", value: facts.from },
        { label: "To", value: facts.to },
        { label: "Last error", value: facts.error }
    ].filter(row => row.value !== "")

    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        title: root.facts !== null && root.facts.kind === "jarvis" ? "Find out why Jarvis failed" : "Find out why the sync failed"
        header: Label {
            width: layout.contentWidth
            text: (root.choosing ? "" : "Run gives these facts to " + root.agent + ". ") + "The agent asks you before it runs a command."
            color: Theme.color.textMuted
            wrapMode: Text.Wrap
        }
        GroupList {
            width: parent.width
            Repeater {
                model: root.rows
                FormRow {
                    id: fact
                    required property var modelData
                    width: parent.width
                    label: modelData.label
                    // A fact holds the job's own text and an engine's error
                    // line, which may hold markup; the agent gets it as it
                    // is, so it shows as it is.
                    Label { width: parent.width; role: "value"; textFormat: Text.PlainText; text: fact.modelData.value; wrapMode: Text.WrapAtWordBoundaryOrAnywhere }
                }
            }
            Field {
                width: parent.width
                visible: root.choosing
                inline: true
                label: root.setting === null ? "" : root.setting.label
                info: root.setting === null ? "" : root.setting.info
                hint: !root.usable ? "Install an agent in [Dev Tools](page:vgs.devtools)"
                    : root.setting === null ? "" : root.setting.description
                error: root.choiceProblem
                onHintPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                Select {
                    id: agentSelect
                    readonly property int saved: root.shell === null ? -1 : root.choices.findIndex(choice => choice.value === root.shell.settings.agent)
                    model: root.choices
                    textRole: "label"
                    placeholderText: root.setting === null ? "" : root.setting.placeholder
                    emptyText: "None yet"
                    currentIndex: saved
                    Accessible.name: root.setting === null ? "" : root.setting.label
                    onActivated: index => root.choose(root.choices[index].value)
                }
            }
        }
        Label { width: parent.width; visible: root.problem !== ""; text: root.problem; color: Theme.color.danger; wrapMode: Text.Wrap }
        footer: RowActions {
            Button {
                id: run
                text: "Run"
                iconName: "play"
                disabledReason: root.agent === "" ? "Choose an agent first." : ""
                onClicked: root.runDraft()
            }
            Button { text: "Cancel"; variant: "secondary"; onClicked: root.shell.surfaces.hide("window") }
        }
    }
}
