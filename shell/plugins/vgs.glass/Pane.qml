import QtQuick
import qs.Commons
import qs.Ui

// Glass pane: the main switch, the style and the surfaces glass appears
// on, which the one deciding place reads (ThemeLogic.glassFor), and the
// compositor's layer glass. Each choice is one shell.json `appearance` key
// written through capability `appearance`: `glassEnabled` and `glassStyle`
// unset at their defaults, `glassSurfaces` holding only the rows that
// differ from their default. A row edit also clears that row's choice kept
// by the version 10 conversion (`glassRememberedChoices`), which Restore
// moves back into the rows. Controls follow the card they lie on and save
// nothing. Layer glass keeps its install, check and rebuild route.
FocusScope {
    id: root

    property var shell: null
    property var failedSave: null
    readonly property var appearance: shell === null ? null : shell.appearance
    readonly property var values: appearance === null ? ({}) : appearance.values
    readonly property bool glassOn: values.glassEnabled !== false
    readonly property var saved: values.glassSurfaces === undefined ? ({}) : values.glassSurfaces
    readonly property var remembered: values.glassRememberedChoices === undefined ? ({}) : values.glassRememberedChoices
    readonly property var layerGlass: shell === null ? null : shell.hyprland.layerGlass
    readonly property bool layerGlassBusy: layerGlass !== null && layerGlass.operation.phase !== "idle"
    readonly property bool layerGlassWaiting: layerGlass !== null && layerGlass.operation.phase === "verifying"
        && layerGlass.observed.kind === "shaders-pending"
    readonly property string layerGlassProblem: layerGlass === null ? "" : layerGlass.operation.reason !== ""
        ? layerGlass.operation.reason : ["eligible", "not-loaded", "checking"].indexOf(layerGlass.observed.kind) === -1
            ? layerGlass.observed.reason : ""
    readonly property string layerGlassProofProblem: layerGlass !== null && layerGlass.proof != null
        && !layerGlass.observed.stale && layerGlass.observed.kind === "eligible" ? layerGlass.proof.reason : ""
    readonly property bool layerGlassChecking: layerGlass !== null && (layerGlass.observed.stale
        || layerGlass.proof != null && layerGlass.proof.kind === "pending" && layerGlass.observed.kind === "eligible")
    readonly property string layerGlassConfigProblem: layerGlass === null ? "" : layerGlass.configProblem || ""
    readonly property string layerGlassIssue: layerGlassConfigProblem || layerGlassProblem || layerGlassProofProblem
    readonly property bool layerGlassRecovery: layerGlass !== null && (layerGlassBusy || layerGlassIssue !== ""
        || (layerGlass.requested && (layerGlassChecking || layerGlass.observed.kind !== "eligible"))
        || (layerGlass.observed.loaded === true && !layerGlass.requested))
    readonly property string offReason: glassOn ? "" : "Turn on Glass first."
    readonly property Item initialFocus: mainSwitch

    // The styles, in the order the select lists them. Auto is the unset
    // key; it has a value of its own so the select can match it, and that
    // value is never written.
    readonly property var styles: [
        { label: "Auto", value: "auto" },
        { label: "Light", value: "light" },
        { label: "Dark", value: "dark" },
        { label: "Clear", value: "clear" }
    ]
    // Copy and order only; an entry added to Theme still gets a switch.
    readonly property var rowCopy: ({
        windows: { label: "Windows", info: "Makes your windows see-through and blurs what is behind them.\nAlso adds a shadow if Use theme shadows is on under Shadows on the [Windows page](page:vgs.windows)." },
        tooltips: { label: "Tooltips", info: "Only the edge changes. Tooltips are never see-through, so that you can always read them." },
        flyouts: { label: "Bar panels" },
        menus: { label: "Menus" },
        launcher: { label: "Launcher" },
        notifications: { label: "Notifications" },
        jarvis: { label: "Jarvis" },
        dock: { label: "Dock" },
        dialogs: { label: "Dialogs" },
        indicators: { label: "Volume and brightness", info: "Also the short messages about your displays." },
        clipboard: { label: "Clipboard" }
    })
    readonly property var rows: {
        const order = Object.keys(rowCopy);
        const position = id => Object.prototype.hasOwnProperty.call(rowCopy, id) ? order.indexOf(id) : order.length;
        return Theme.glassSurfaceRows.slice().sort((a, b) => position(a.id) - position(b.id));
    }
    readonly property string styleShown: typeof values.glassStyle === "string" ? values.glassStyle : "auto"
    readonly property bool clearWaits: glassOn && Theme.glassStyle === "clear" && !Theme.layerGlassReady

    function open(payloadJson) {}
    function close() {}
    onShellChanged: if (shell !== null) shell.hyprland.refreshLayerGlass()

    function answer(key, reply) {
        failedSave = Reply.saveRefusal(key, reply);
        if (reply !== "ok") console.warn("glass: appearance " + reply);
    }
    function openSettingsFile() {
        const save = failedSave;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }

    function write(key, value) {
        return value === undefined ? appearance.unset(key) : appearance.set(key, value);
    }

    function setSurface(next, row, on) {
        if (on === row.defaultOn) delete next[row.id];
        else next[row.id] = on ? "on" : "off";
    }

    function writeSurfaces(next) {
        return write("glassSurfaces", Object.keys(next).length > 0 ? next : undefined);
    }

    function choose(row, on) {
        const next = Object.assign({}, saved);
        setSurface(next, row, on);
        let reply = writeSurfaces(next);
        if (reply === "ok" && remembered[row.id] !== undefined) {
            const kept = Object.assign({}, remembered);
            delete kept[row.id];
            reply = write("glassRememberedChoices", Object.keys(kept).length > 0 ? kept : undefined);
        }
        answer(row.id, reply);
    }

    function restore() {
        const next = Object.assign({}, saved);
        for (const row of rows)
            if (remembered[row.id] !== undefined) setSurface(next, row, remembered[row.id] === "on");
        let reply = writeSurfaces(next);
        if (reply === "ok") reply = write("glassRememberedChoices", undefined);
        answer("restore", reply);
    }

    function chooseLayerGlass(enabled, rebuild) {
        const done = result => { if (!result.ok) console.warn("glass: layer-glass " + result.reason); };
        const reply = rebuild ? shell.appearance.rebuildLayerGlass("layer-glass", "layer-glass-control", done)
            : shell.appearance.chooseLayerGlass(enabled, "layer-glass", "layer-glass-control", done);
        if (reply !== "ok") console.warn("glass: layer-glass " + reply);
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        GroupList {
            width: parent.width
            rowStyle: "settings"

            FormRow {
                width: parent.width
                label: "Glass"
                refusal: root.failedSave?.key === "glassEnabled" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                Switch {
                    id: mainSwitch
                    objectName: "glassMain"
                    size: "sm"
                    Accessible.name: "Glass"
                    checked: root.glassOn
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.glassOn);
                        root.answer("glassEnabled", root.write("glassEnabled", wanted ? undefined : false));
                    }
                }
            }

            FormRow {
                width: parent.width
                label: "Style"
                refusal: root.failedSave?.key === "glassStyle" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                info: "For the launcher, notifications and Jarvis. Everything else follows your theme.\nClear is see-through, and needs Lens effect."
                Select {
                    objectName: "glassStyle"
                    Accessible.name: "Style"
                    disabledReason: root.offReason
                    model: root.styles
                    textRole: "label"
                    currentIndex: root.styles.findIndex(style => style.value === root.styleShown)
                    onActivated: index => {
                        const wanted = root.styles[index].value;
                        root.answer("glassStyle", root.write("glassStyle", wanted === "auto" ? undefined : wanted));
                    }
                }
            }

            Callout {
                visible: root.clearWaits
                width: parent.width
                tone: "info"
                text: root.layerGlass !== null && root.layerGlass.requested
                    ? "Clear is not see-through yet. It will be when Lens effect is ready."
                    : "Clear is not see-through yet. Turn on Lens effect below."
            }

            Disclosure {
                width: parent.width
                text: "Where glass appears"

                GroupList {
                    rowStyle: "settings"

                    Repeater {
                        model: root.rows

                        FormRow {
                            id: surfaceRow
                            required property var modelData
                            readonly property var presentation: Object.prototype.hasOwnProperty.call(root.rowCopy, modelData.id)
                                ? root.rowCopy[modelData.id] : null
                            width: parent === null ? 0 : parent.width
                            label: presentation === null ? modelData.id : presentation.label
                            refusal: root.failedSave?.key === modelData.id ? root.failedSave : null
                            onRefusalActivated: root.openSettingsFile()
                            info: presentation === null ? "" : presentation.info || ""
                            onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                            Checkbox {
                                objectName: "glass-" + modelData.id
                                Accessible.name: surfaceRow.label
                                disabledReason: root.offReason
                                checked: Theme.glassSurfaceChoice(modelData.id)
                                onToggled: {
                                    const wanted = checked;
                                    checked = Qt.binding(() => Theme.glassSurfaceChoice(modelData.id));
                                    root.choose(modelData, wanted);
                                }
                            }
                        }
                    }
                }
            }

            FormRow {
                width: parent.width
                visible: Theme.glassFor("windows").on
                label: "Window glow"
                refusal: root.failedSave?.key === "windowGlow" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                Switch {
                    size: "sm"
                    Accessible.name: "Window glow"
                    checked: root.values.windowGlow === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.values.windowGlow === true);
                        root.answer("windowGlow", root.write("windowGlow", wanted ? true : undefined));
                    }
                }
            }

            FormRow {
                visible: Object.keys(root.remembered).length > 0
                width: parent.width
                label: ""
                refusal: root.failedSave?.key === "restore" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                RowAction {
                    text: "Restore earlier choices"
                    onClicked: root.restore()
                }
            }

            FormRow {
                width: parent.width
                label: "Lens effect"
                info: "Bends what is behind the glass at its edges, like a real lens.\nYou see it on notifications and on Jarvis, and with the Clear style on the launcher too."
                Switch {
                    size: "sm"
                    Accessible.name: "Lens effect"
                    disabledReason: root.layerGlassBusy && !root.layerGlassWaiting ? "Wait until the current change is finished."
                        : root.layerGlassConfigProblem || (checked || root.layerGlass === null ? "" : root.layerGlass.disabledReason)
                    checked: root.layerGlass !== null && (root.layerGlass.requested || root.layerGlassWaiting)
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.layerGlass !== null && (root.layerGlass.requested || root.layerGlassWaiting));
                        root.chooseLayerGlass(wanted, false);
                    }
                }
            }

            FormRow {
                visible: root.layerGlassRecovery
                width: parent.width
                label: "Status"
                Label {
                    width: parent.width
                    text: root.layerGlassWaiting ? "Waiting for a notification" : root.layerGlassBusy ? "Working…"
                        : root.layerGlassConfigProblem !== "" ? "Needs attention"
                        : root.layerGlass === null || root.layerGlassChecking ? "Checking…"
                        : root.layerGlassIssue !== "" ? "Needs attention"
                        : root.layerGlass.observed.kind === "eligible" ? "On"
                        : root.layerGlass.observed.kind === "not-loaded" ? "Off" : "Checking…"
                }
            }

            FormRow {
                visible: root.layerGlassRecovery
                width: parent.width
                label: ""
                RowActions {
                    width: Math.min(implicitWidth, parent.width)
                    RowAction {
                        text: "Check again"
                        disabledReason: root.layerGlassBusy && !root.layerGlassWaiting ? "Wait until the current change is finished." : ""
                        onClicked: root.shell.hyprland.retryLayerGlass()
                    }
                    RowAction {
                        visible: root.layerGlass !== null && (root.layerGlass.requested || root.layerGlass.observed.loaded === true)
                            && root.layerGlass.observed.kind !== "eligible"
                        text: "Rebuild"
                        disabledReason: root.layerGlassBusy ? "Wait until the current change is finished."
                            : root.layerGlassConfigProblem || (root.layerGlass === null ? "" : root.layerGlass.disabledReason)
                        onClicked: root.chooseLayerGlass(true, true)
                    }
                    RowAction {
                        visible: root.layerGlass !== null && root.layerGlass.observed.loaded === true && !root.layerGlass.requested
                        text: "Turn off"
                        disabledReason: root.layerGlassBusy && !root.layerGlassWaiting ? "Wait until the current change is finished." : root.layerGlassConfigProblem
                        onClicked: root.chooseLayerGlass(false, false)
                    }
                }
            }

            Callout {
                visible: root.layerGlassIssue !== ""
                width: parent.width
                tone: root.layerGlass !== null && root.layerGlassConfigProblem === ""
                    && root.layerGlass.operation.reason === "" && root.layerGlass.observed.kind === "shaders-pending" ? "info" : "danger"
                text: root.layerGlassIssue
                plain: true
            }
        }
    }
}
