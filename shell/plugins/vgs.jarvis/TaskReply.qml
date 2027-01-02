import QtQuick
import qs.Commons
import qs.Ui

// The editor under a task on the console's Reply and Snooze pages: the
// owner's draft or the time the task returns, with the one button that
// sends it. The task, its draft and the action are OwnerTasks'.
Column {
    id: root

    required property OwnerTasks tasks
    property int returnTimeIndex: 0
    readonly property bool replying: tasks.editing !== null && tasks.editing.action === "reply"
    readonly property string task: tasks.editing === null ? "" : tasks.editing.id
    // The page's first control.
    readonly property Item firstControl: replying ? replyField : laterDate.input
    readonly property var row: tasks.editing === null ? null : tasks.rowOf(task)
    // Whether a whole list without the task says that it is gone. A computer
    // that was not read, or a section the daemon does not read now, can say
    // nothing of it.
    readonly property bool listWhole: tasks.list.kind === "ready" && tasks.trouble === null && tasks.current.read
        && Object.values(tasks.sections).every(section => section.hidden === 0)

    spacing: Theme.stack.group

    // The page opened on a task: its draft, or tomorrow morning.
    function begin() {
        if (replying) {
            replyField.text = tasks.drafts[task] === undefined ? "" : tasks.drafts[task];
            replyField.cursorPosition = replyField.length;
            return;
        }
        const tomorrow = new Date();
        tomorrow.setDate(tomorrow.getDate() + 1);
        laterDate.date = laterDate.stamp(tomorrow.getFullYear(), tomorrow.getMonth() + 1, tomorrow.getDate());
        returnTimeIndex = 0;
    }
    function laterInstant() {
        const date = laterDate.parse(laterDate.displayText);
        if (date === null) return null;
        return new Date(date.y, date.m - 1, date.d, [9, 12, 17][laterTime.currentIndex]).toISOString();
    }
    // Why the page cannot send now, or "".
    function reason() {
        if (tasks.busyReason !== "") return tasks.busyReason;
        if (row === null) return listWhole ? "This task is no longer in your list. Choose Back to see your other tasks." : "This task cannot be shown at the moment. Choose Back to check the list.";
        if (replying) return replyField.text.trim() === "" ? "Write something first."
            : /[\x00-\x09\x0b-\x1f\x7f]/.test(replyField.text) ? "Your text has hidden signs in it. Type it again."
            : replyField.text.length > 4096 ? "Your answer can have up to 4,096 characters." : "";
        const until = laterInstant();
        return until === null ? "Choose a date." : Date.parse(until) <= Date.now() ? "Choose a later time." : "";
    }

    // What the page must say before its editor: the task moved on under the
    // owner, the action did not go, or Jarvis has not confirmed it.
    Callout {
        objectName: "taskChanged"
        visible: root.tasks.editing !== null && root.tasks.editing.changed
        plain: true
        text: "This task changed. Read it again before you send."
    }
    Callout {
        objectName: "replyProblem"
        visible: root.tasks.problemText !== ""
        tone: "danger"
        plain: true
        text: root.tasks.problemText
    }
    OwnerTasks.TaskNotice {
        objectName: "taskHeld"
        notice: root.tasks.noticeOf(root.tasks.editing)
        onActivated: root.tasks.sendAgain()
    }
    Item {
        visible: root.replying
        width: parent.width
        implicitHeight: replyScroll.height
        FieldFrame { anchors.fill: parent; target: replyField }
        ScrollArea {
            id: replyScroll
            width: parent.width
            implicitHeight: Math.min(replyField.implicitHeight, Theme.size.control.lg * 8)
            height: implicitHeight
            // TextEdit does not scroll itself. The shared ScrollArea owns the
            // wheel and the overflow; cursor changes reveal its line.
            // https://doc.qt.io/qt-6/qml-qtquick-textedit.html
            TextArea {
                id: replyField
                objectName: "replyField"
                width: replyScroll.contentWidth
                framed: false
                minimumHeight: Theme.size.control.lg * 2
                placeholderText: "Write your reply"
                textFormat: TextEdit.PlainText
                readOnly: root.tasks.busyReason !== "" && !root.tasks.settling
                onTextChanged: if (root.replying && activeFocus) root.tasks.setDraft(root.task, text)
                onCursorRectangleChanged: {
                    replyScroll.contentY = Math.max(0, Math.min(replyScroll.contentHeight - replyScroll.height,
                        Math.max(cursorRectangle.y + cursorRectangle.height - replyScroll.height,
                            Math.min(replyScroll.contentY, cursorRectangle.y))));
                }
                // Tab leaves the box; a reply holds no tab character.
                Keys.onPressed: event => {
                    const back = event.key === Qt.Key_Backtab || event.key === Qt.Key_Tab && event.modifiers === Qt.ShiftModifier;
                    if (!back && !(event.key === Qt.Key_Tab && event.modifiers === Qt.NoModifier)) return;
                    replyField.nextItemInFocusChain(!back).forceActiveFocus(back ? Qt.BacktabFocusReason : Qt.TabFocusReason);
                    event.accepted = true;
                }
            }
        }
    }
    Column {
        visible: !root.replying
        width: parent.width
        spacing: Theme.stack.inline
        Label { role: "body"; text: "Return date and time" }
        Flow {
            width: parent.width
            spacing: Theme.stack.inline
            DateField { id: laterDate }
            ResultsFilter {
                id: laterTime
                accessibleLabel: "Return time"
                model: ["9:00 am", "Noon", "5:00 pm"]
                currentIndex: root.returnTimeIndex
                onActivated: index => root.returnTimeIndex = index
            }
        }
    }
    Button {
        objectName: "taskSend"
        anchors.right: parent.right
        text: root.replying ? "Send reply" : "Snooze"
        disabledReason: root.reason()
        onClicked: root.tasks.sendEditing(root.replying ? replyField.text : "", root.replying ? null : root.laterInstant())
    }
}
