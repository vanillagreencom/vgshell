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
    // to Setup.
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
        const current = reply.indexOf("{") === 0 ? JSON.parse(reply) : { facts: null, agent: "", choices: [], usable: false };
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
        choiceProblem = reply === "ok" ? "" : "VGS could not save this agent. Try again.";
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
        else if (reply !== "recovery") problem = "The agent could not open. Check its installation, then try again.";
    }
    // The facts in the order the prompt names them (Diagnose.js).
    readonly property var rows: facts === null ? [] : facts.kind === "jarvis" ? [
        { label: "Error", value: facts.title },
        { label: "Cause", value: facts.cause }
    ].filter(row => row.value !== "") : [
        { label: "System job", value: facts.unit },
        { label: "Name", value: facts.name },
        { label: "Engine", value: facts.engine },
        { label: "From", value: facts.from },
        { label: "To", value: facts.to },
        { label: "Last error", value: facts.error }
    ].filter(row => row.value !== "")

    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        title: root.facts !== null && root.facts.kind === "jarvis" ? "Diagnose a Jarvis error" : "Diagnose a failed sync job"
        header: Label {
            width: layout.contentWidth
            text: (root.choosing ? "" : "Run opens " + root.agent + " with these facts. ") + "The agent asks you before it runs a command."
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
                hint: !root.usable ? "Install an agent from the [Setup tab](page:vgs.agent-debug/Setup)"
                    : root.setting === null ? "" : root.setting.description
                error: root.choiceProblem
                onHintPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                Select {
                    id: agentSelect
                    readonly property int saved: root.shell === null ? -1 : root.choices.findIndex(choice => choice.value === root.shell.settings.agent)
                    model: root.choices
                    textRole: "label"
                    placeholderText: root.setting === null ? "" : root.setting.placeholder
                    emptyText: "None found yet"
                    currentIndex: saved
                    Accessible.name: root.setting === null ? "" : root.setting.label
                    onActivated: index => {
                        // A choice breaks the binding, and a refused one
                        // must show the saved agent again.
                        currentIndex = Qt.binding(() => saved);
                        root.choose(root.choices[index].value);
                    }
                }
            }
        }
        Label { width: parent.width; visible: root.problem !== ""; text: root.problem; color: Theme.color.danger; wrapMode: Text.Wrap }
        footer: RowActions {
            Button {
                id: run
                text: "Run"
                iconName: "play"
                disabledReason: root.agent === "" ? "Set an agent first." : ""
                onClicked: root.runDraft()
            }
            Button { text: "Cancel"; variant: "secondary"; onClicked: root.shell.surfaces.hide("window") }
        }
    }
}
