import QtQuick
import qs.Commons
import qs.Ui
import "Remote.js" as Remote

FocusScope {
    id: root

    property var shell: null
    property var payload: ({})
    readonly property Item initialFocus: content
    property var question: null
    property string saveProblem: ""

    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var session: values.session === undefined ? null : values.session
    readonly property bool hosting: shell === null || shell.settings.hosting !== false
    readonly property var profiles: shell === null ? [] : shell.settings.profiles
    readonly property var spec: shell === null ? ({}) : shell.manifest.schema.profiles
    readonly property string hostingProblem: values.hostingProblem ?? ""

    function open(payloadJson) {
        payload = payloadJson ? JSON.parse(payloadJson) : {};
    }
    function close() {
        question = null;
    }

    function save(key, value) {
        const reply = shell.configure.set(key, value);
        saveProblem = reply === "ok" ? "" : "Could not save. Try again.";
    }
    function addProfile() {
        let id = 1;
        while (profiles.some(profile => profile.name === String(id))) id++;
        save("profiles", profiles.concat([Object.assign({ name: String(id) }, spec.defaults)]));
    }
    function editProfile(name, field, value) {
        save("profiles", profiles.map(profile => profile.name === name
            ? Object.assign({}, profile, { [field]: value }) : profile));
    }
    function answer(accepted) {
        const asked = question;
        question = null;
        if (asked !== null) asked.answer(accepted);
    }
    // The service refuses in plain words through a notification.
    function connect(profile) {
        shell.ipc.call("connect", profile.name);
    }
    function signIn(profile) {
        const reply = shell.tui.run("sign-in", [profile.host]);
        if (reply !== "ok") console.warn("remote-desktop pane: sign-in " + reply);
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        Section {
            width: content.width
            title: "This computer"

            GroupList {
                rowStyle: "settings"
                SettingField {
                    key: "hosting"
                    spec: root.shell === null ? ({}) : root.shell.manifest.schema.hosting
                    value: root.hosting
                    problem: root.hostingProblem
                    onApply: value => root.save("hosting", value)
                    onOpenPage: (page, tab) => root.shell.surfaces.openPage(page, tab)
                }

                Field {
                    width: parent.width
                    visible: root.session !== null && root.session.active
                    inline: true
                    label: "Connected now"
                    lines: visible ? Remote.tooltip(root.session).details : []

                    Label {
                        role: "value"
                        textFormat: Text.PlainText
                        text: root.session !== null && root.session.active ? Remote.tooltip(root.session).title : ""
                    }
                }
            }
        }

        Callout {
            width: parent.width
            visible: text !== ""
            tone: "danger"
            text: root.saveProblem
        }

        Section {
            width: content.width
            title: "Computers"
            EntryList {
                width: parent.width
                addText: "Add computer"
                rows: root.profiles.map(profile => ({
                    key: profile.name,
                    item: profile,
                    text: profile.host || "No computer",
                    secondary: Remote.summary(profile, root.spec.items),
                    actions: profile.host === "" ? [] : [
                        { key: "sign-in", text: "Set up sign-in", name: "Set up sign-in to " + profile.host },
                        { key: "connect", text: "Connect", name: "Connect to " + profile.host }
                    ],
                    remove: {
                        key: "remove", text: "Remove",
                        name: "Remove " + (profile.host || "this computer"),
                        confirm: Object.keys(root.spec.defaults).some(field => profile[field] !== root.spec.defaults[field])
                    }
                }))
                onAdded: root.addProfile()
                onActed: (key, action) => {
                    const profile = root.profiles.find(item => item.name === key);
                    if (action.key === "sign-in") root.signIn(profile);
                    else if (action.key === "connect") root.connect(profile);
                    else if (action.key === "remove") root.save("profiles", root.profiles.filter(item => item.name !== key));
                }
                onAsked: question => root.question = question
                fields: Component {
                    Column {
                        id: editor
                        readonly property var profile: entry.item
                        spacing: Theme.stack.row
                        function unsaved() {
                            for (let i = 0; i < editors.count; i++)
                                if (editors.itemAt(i).edited) return true;
                            return false;
                        }

                        Repeater {
                            id: editors
                            model: Object.keys(root.spec.items)
                            SettingField {
                                required property string modelData
                                key: modelData
                                spec: root.spec.items[modelData]
                                value: editor.profile[modelData]
                                choices: modelData === "host" ? root.values.hosts || [] : []
                                onApply: value => root.editProfile(editor.profile.name, modelData, value)
                            }
                        }
                    }
                }
            }
        }
    }

    ModalDialog {
        shown: root.question !== null
        title: root.question === null ? "" : root.question.title
        message: root.question === null ? "" : root.question.message
        actions: root.question === null ? [] : root.question.actions
        onAccepted: root.answer(true)
        onRejected: root.answer(false)
    }
}
