import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Conversation.js" as Conversation
import "History.js" as History

// The console's History page: one list of conversations, coding tasks and
// problems, newest first in Today, This week and Earlier, each row led by
// its kind's mark. The console holds the search and the filter in its
// header.
Column {
    id: root

    property var shell: null
    property var values: ({})
    // Whether the daemon takes a coding task's Open and Stop.
    property bool ready: false
    // Whether the page is in the console's stack: the list is computed only
    // then, so a conversation's partials rebuild nothing behind Chat.
    property bool shown: false
    property string query: ""
    property string kind: "all"
    property var problems: []
    property string problem: ""

    // The conversation with ID opens from SOURCE, its button.
    signal conversationAsked(string id, var source)
    // A problem ROW's own way on: its Settings page or the message box.
    signal problemAsked(var row)
    signal problemSaid(string text)
    // Stop took the action the focus was on, by REASON.
    signal focusReleased(int reason)

    readonly property var entries: shown ? History.entries({ sessions: Conversation.sessions(Array.isArray(values.conversation) ? values.conversation : []),
        tasks: Array.isArray(values.taskList) ? values.taskList : [], problems: problems }, query, kind) : []
    readonly property var groups: History.groups(entries, Time.now.getTime())
    readonly property var byKey: {
        const keyed = {};
        for (const entry of entries) keyed[entry.key] = entry;
        return keyed;
    }
    readonly property string emptyText: query.trim() !== "" ? "Nothing matches your search"
        : ({ all: "Nothing in history yet", conversation: "No conversations yet", task: "No coding tasks", problem: "No recent failures" })[kind]

    function taskState(row) {
        const words = { starting: "Starting", working: "Working", waiting: "Waiting for you",
            "reported-ok": "Done as reported", failed: "Failed", "reported-failed": "Failed",
            stopped: "Stopped", lost: "Lost", exited: "Stopped", noisy: "Task record unreadable" };
        return words[row.state];
    }
    function taskTone(row) {
        return ["failed", "reported-failed", "lost"].includes(row.state) ? "danger" : row.state === "waiting" || row.state === "noisy" ? "warning"
            : row.state === "reported-ok" ? "success" : ["starting", "working"].includes(row.state) ? "info" : "neutral";
    }
    function taskFailure(row) {
        return row.failure === null ? "" : typeof row.failure === "number" ? "Exited with code " + row.failure : String(row.failure);
    }
    // The actions ROW's own task takes, in its row: Open while its process
    // is alive, since Tasks.derive clears endedAt then and a failed turn can
    // still be alive, and Stop while it runs. A starting process has no
    // terminal to open yet.
    function taskActions(row) {
        const waits = ready ? "" : "Wait for Jarvis to be ready.";
        const actions = [];
        if (row.endedAt === null)
            actions.push({ id: "open", label: "Open", disabledReason: waits || (row.state === "starting" ? "Wait for the task's terminal to start." : "") });
        if (["starting", "working", "waiting"].includes(row.state)) actions.push({ id: "stop", label: "Stop", disabledReason: waits });
        return actions;
    }
    // ACTION on ROW's task, from SOURCE, the row's button.
    function taskAction(action, row, source) {
        const offered = taskActions(row).find(item => item.id === action);
        if (shell === null || offered === undefined || offered.disabledReason !== "") return;
        const reply = shell.ipc.call(action === "stop" ? "stop-task" : "open-task", row.id);
        problemSaid(reply === "ok" ? "" : reply === "refused: jarvis=not-ready" ? "Jarvis is not ready"
            : action === "stop" ? "The coding task could not be stopped" : "The coding task could not be opened");
        // A stopped task's row drops its Open and Stop. Hand the focus on
        // before that republish removes the focused button, keeping the
        // keyboard or pointer focus reason.
        if (reply === "ok" && action === "stop") focusReleased(source === null ? Qt.OtherFocusReason : source.focusReason);
    }

    Callout { visible: root.problem !== ""; width: parent.width; tone: "danger"; iconName: "circle-alert"; plain: true; text: root.problem }
    EmptyState { visible: root.groups.length === 0; width: parent.width; placement: "top"; text: root.emptyText }
    Repeater {
        // ScriptModel string keys retain delegates on Quickshell 0.3.1; current payloads stay in the canonical list (DeviceList.qml).
        model: ScriptModel { values: root.groups.map(group => group.name) }
        Column {
            id: historyGroup
            required property string modelData
            readonly property var group: root.groups.find(entry => entry.name === modelData)
            visible: group !== undefined
            width: root.width
            SectionHeader { text: historyGroup.modelData }
            GroupList {
                id: groupRows
                width: parent.width
                Repeater {
                    // ScriptModel string keys retain delegates on Quickshell 0.3.1; current payloads stay in the canonical list (DeviceList.qml).
                    model: ScriptModel { values: historyGroup.group === undefined ? [] : historyGroup.group.rows.map(entry => entry.key) }
                    // One row per entry key, led by its kind's mark: a
                    // conversation's title and last turn with Open; a
                    // coding task's goal, formatted, with its state and
                    // its own Open and Stop; and a problem's sentence and
                    // cause with its link. ENTRY is null while its key is
                    // not in the list: the keyed model and byKey follow
                    // entries one after the other, so a row can stand a
                    // moment before its entry comes or after it goes. KIND
                    // and ROW then change one after the other too, and a
                    // binding that read both could see a kind with no row,
                    // so each binding that reads a field of the row reads
                    // ENTRY alone.
                    MessageRow {
                        id: historyRow
                        required property string modelData
                        readonly property var entry: root.byKey[modelData] ?? null
                        readonly property bool live: entry !== null
                        readonly property string kind: live ? entry.kind : ""
                        readonly property var row: live ? entry.row : null
                        visible: live
                        width: groupRows.width
                        padded: false
                        avatarIcon: ({ conversation: "message-square", task: "code", problem: "circle-alert" })[kind] ?? ""
                        sender: entry === null ? "" : entry.kind === "task" ? entry.row.agent : entry.kind === "problem" ? "Jarvis" : ""
                        timeText: entry === null ? "" : Timestamp.text(entry.at, Time.now.getTime())
                        title: entry !== null && (entry.kind === "conversation" || entry.kind === "problem") ? entry.row.title : ""
                        bodyText: entry === null ? "" : entry.kind === "conversation" ? String(entry.row.turns[entry.row.turns.length - 1].text)
                            : entry.kind === "problem" ? entry.row.body : ""
                        bodyLines: kind === "conversation" ? 1 : 0
                        bodyComponent: kind === "task" ? taskBody : null
                        stateText: entry !== null && entry.kind === "task" ? root.taskState(entry.row) : ""
                        stateTone: entry !== null && entry.kind === "task" ? root.taskTone(entry.row) : "neutral"
                        actions: entry !== null && entry.kind === "task" ? root.taskActions(entry.row)
                            : entry !== null && entry.kind === "conversation" ? [{ id: "open", label: "Open" }] : []
                        linkText: entry !== null && entry.kind === "problem" ? entry.row.action : ""
                        onSourceActivated: { if (kind === "problem") root.problemAsked(row); }
                        onActionTriggered: action => {
                            const source = actionAt(actions.findIndex(item => item.id === action));
                            if (kind === "task") root.taskAction(action, row, source);
                            else if (kind === "conversation") root.conversationAsked(row.id, source);
                        }
                        Component {
                            id: taskBody
                            Column {
                                width: parent ? parent.width : 0
                                spacing: Theme.row.lineGap
                                LinkText {
                                    width: parent.width
                                    role: "body"
                                    markdown: true
                                    wrapMode: Text.Wrap
                                    text: historyRow.entry !== null ? historyRow.entry.row.goal : ""
                                    onAddressActivated: url => { if (root.shell === null || root.shell.run.detached(DesktopLaunch.open(url)) !== "ok") root.problemSaid("The link could not be opened."); }
                                }
                                Label {
                                    visible: text !== ""
                                    width: parent.width
                                    role: "body"
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    text: historyRow.entry !== null ? root.taskFailure(historyRow.entry.row) : ""
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
