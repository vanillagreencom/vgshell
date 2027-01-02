import QtQuick
import qs.Commons
import qs.Ui
import "Steps.js" as Steps

// One Status row of a plugin's page, drawn from one entry of its manager
// row's `status` (PluginLogic.statusRows) as StatusLines: the entry's label
// beside its value and the entry's hint; the words of the hint the entry's
// `link` names open that address through `openLink`, and a page reference
// in a hint (LinkText), or in an entry's or item's info, asks for its page
// through `openPage`. Beside its value the row draws `action` and
// `asideAction`, the buttons its page reads for the entry on Details
// (Steps.lineButtons), and emits `actionPressed` with the one pressed;
// `actionReply`, the last refusal of their presses, reads in place of the
// entry's own. A presence
// or a state that needs the user draws as a Badge after the label.
// Its hint and further lines wrap under the row. Other values draw
// as one line of text, a time through
// Timestamp; an entry its plugin will publish soon as Checking…
// (Steps.statusView). A presence
// list draws its label and hint alone, "None found" while the list is
// empty, then one line per item: the item's label, with the help of
// its own `info` when it carries one, beside its presence, its
// hint, and, for an item that is a secret's presence, Add key
// in the value's place while nothing is stored, or Replace after it
// (Steps.itemView). The items are an EntryList, where a stored key's cross
// removes it once the page's window has asked (`asked`). On Settings (`settingsContext`), a stored key list
// draws no head, since its field or its group names what its keys are for:
// each key reads as plain text, and while the list has no key to draw, its one
// sentence (Steps.keyListView) stands in their place unless the setting
// already explains why the list is empty. A key of a list
// that declares a `sourceAction` offers it under its hint while the
// plugin is on, which the manager opens for that key's account
// (`panel.actSource`); its refusal reads under the key apart from the
// key's own write. No row takes an edit
// of a value: a key's step goes to the manager through `panel` (D061).
GroupList {
    id: row

    property bool referenced: false

    // One entry of a manager row's `status`, or null for a row whose entry
    // left the page's manager row before the row itself goes.
    required property var entry
    // The Settings panel, whose manager calls store and clear a key and
    // whose `replyOf` and `writing` each line reads, and the plugin's id.
    required property Item panel
    required property string pluginId
    // The plugin's `secrets` label, which a line's masked field asks for.
    property string secretLabel: ""
    // The plugin as the page reads it (PluginPage.plugin).
    required property var plugin
    // Whether the row is a stored key list on Settings.
    property bool settingsContext: false
    property bool hasFieldHint: false
    // The buttons of Steps.lineButtons, each null for none.
    property var action: null
    property var asideAction: null
    property string actionReply: ""

    signal openLink(var link)
    signal actionPressed(var button)
    signal openPage(string page, string tab)
    signal asked(var question)

    // The panel's last refusal or failure of this row's entry, or of
    // ACCOUNT's secret in it, "" for none and while the page is torn down,
    // when `panel` is already null.
    function replyOf(account) {
        return panel === null || entry === null ? "" : panel.replyOf(pluginId, entry.key, account);
    }
    // The panel's last refusal of ACCOUNT's source action, "" for none.
    function sourceReplyOf(account) {
        return panel === null || entry === null ? "" : panel.replyOf(pluginId, entry.key, panel.sourceKey(account));
    }
    // Which write of ACCOUNT runs: "store", "clear" or "".
    function writingOf(account) {
        return panel === null || entry === null || panel.writing === null || panel.writing.step !== panel.stepKey(pluginId, entry.key, account) ? "" : panel.writing.verb;
    }

    // What the row draws: Steps.statusView of its entry, a time in the
    // shell's one wording of a past moment, which reads Time.now and so
    // moves on with the clock.
    readonly property var view: Steps.statusView(entry, ms => Timestamp.text(ms, Time.now.getTime()))
    // What the row draws of a stored key list on Settings.
    readonly property var keys: settingsContext && entry !== null ? Steps.keyListView(entry, plugin, hasFieldHint) : null
    // The key's source action, offered while the plugin is on.
    readonly property string sourceLabel: entry === null || entry.sourceAction === null || !plugin.enabled ? "" : entry.sourceAction.label

    // Whether the row's last line ends in sub-text (StatusLine.subText), so
    // a row that holds it takes the room under it a Field takes.
    readonly property bool subText: itemLines.rows.length === 0 ? head.subText : itemLines.lastBuilt !== null && itemLines.lastBuilt.subText

    visible: entry !== null

    StatusLine {
        id: head
        visible: row.keys === null || row.keys.note !== ""
        width: row.width
        label: row.keys === null ? row.view.label : ""
        referenced: row.referenced && label !== ""
        hint: row.keys === null ? row.view.hint : row.keys.note
        hintLink: row.keys !== null || row.view.link === null ? "" : row.view.link.text
        onHintLinkActivated: row.openLink(row.view.link)
        onHintPageActivated: (page, tab) => row.openPage(page, tab)
        onInfoPageActivated: (page, tab) => row.openPage(page, tab)
        info: row.keys === null ? row.view.info : ""
        tone: row.keys === null ? row.view.tone : ""
        text: row.keys === null ? row.view.text : ""
        plainState: row.view.plainState
        lines: row.keys === null ? row.view.lines : []
        muted: row.view.muted
        error: row.actionReply !== "" ? row.actionReply : row.replyOf()
        liveReason: row.plugin.enabled ? "" : Reply.line("refused: disabled=" + row.pluginId)
        action: row.action
        onAct: row.actionPressed(row.action)
        asideAction: row.asideAction
        onAside: row.actionPressed(row.asideAction)
    }

    EntryList {
        id: itemLines
        width: row.width
        attached: true
        rows: (row.keys === null ? row.view.items : row.keys.items).map(item => ({ key: item.key, text: item.label, item: item,
            remove: item.access !== "disconnect" ? null : { key: "remove", text: "Remove", name: "Remove " + item.label, confirm: true,
                question: "VGS deletes the saved key." } }))
        editable: row.panel !== null && row.panel.writing === null
        onAsked: question => row.asked(question)
        onActed: key => {
            const secret = rows.find(entry => entry.key === key).item.secret;
            builtOf(key).write(() => row.panel.clearSecret(row.pluginId, row.entry.key, secret));
        }
        field: Component {
            StatusLine {
                readonly property var item: entry.item
                readonly property var presence: row.settingsContext ? Steps.keyView(item, row.plugin) : Steps.itemView(item)
                width: parent.width
                label: item.label
                info: item.info
                // A saved key with its own guide needs the input hint only
                // while the user is entering a replacement.
                hint: item.value === "present" && sourceShown && !entering ? ""
                    : SetupState.hintOf([item.hint, row.settingsContext ? presence.note : ""])
                onHintPageActivated: (page, tab) => row.openPage(page, tab)
                onInfoPageActivated: (page, tab) => row.openPage(page, tab)
                // The key's own write reads in its value's place while it runs.
                tone: writing !== "" ? "" : presence.tone
                text: writing !== "" ? Steps.WRITE_WORDS[writing] : presence.text
                danger: writing === "" && row.settingsContext && presence.danger
                access: item.access
                secretLabel: row.secretLabel
                busy: row.panel !== null && row.panel.writing !== null
                writing: row.writingOf(item.secret)
                // A key's write and its source action each keep their own
                // reply, so a later success of one never clears the other's.
                error: [row.replyOf(item.secret), row.sourceReplyOf(item.secret)].filter(reply => reply !== "").join(" ")
                sourceLabel: item.secret === "" ? "" : row.sourceLabel
                onStoreSecret: value => row.panel.storeSecret(row.pluginId, row.entry.key, item.secret, value)
                onSource: row.panel.actSource(row.pluginId, row.entry.key, item.secret)
            }
        }
    }
}
