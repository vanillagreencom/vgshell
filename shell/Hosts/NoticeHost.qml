import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Core
import qs.Commons
import qs.Ui

// Hide the notice during installation so its floating TUI shows whole.
// A notice retained by the next scan maps anew and takes the keyboard.
// Keep the scrim outside the input mask: notices dim the desktop but
// must not block pointer input outside their dialog.
// References use the core's one route, including its file edit route.
Scope {
    id: host

    Component.onCompleted: Plugins.registerHost("notice", host)

    // The dialog, for a validation row that reads its focus.
    readonly property Item dialog: loader.item === null ? null : loader.item.dialog
    // The scrim under it, for a validation row that reads where it is drawn.
    readonly property Item scrim: loader.item === null ? null : loader.item.scrim

    // Keep an unanswered notice pending while its accepted continuation owns
    // the keyboard. Use the existing TUI and manager-window lifetimes, not a
    // focus-mode change: Exclusive locks out every other window (0.3.1):
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Wayland/WlrKeyboardFocus/
    property var reference: null
    property string settingsOpenError: ""
    // Unrelated windows and runs must not prolong this continuation.
    // Keep these bindings independent of the reference they settle:
    // https://doc.qt.io/qt-6/qtqml-syntax-propertybinding.html
    readonly property bool editorLive: Capabilities.tuis.coreRunning("edit")
    readonly property var openWindows: Plugins.hosts.window === undefined ? [] : Plugins.hosts.window.openIds
    onEditorLiveChanged: settleReference()
    onOpenWindowsChanged: settleReference()

    function referenceLive(continuation) {
        switch (continuation.kind) {
        case "editor":
            return editorLive;
        case "window":
            return openWindows.includes(continuation.id);
        }
        throw new Error("notices: reference kind " + JSON.stringify(continuation.kind) + " has no lifetime");
    }

    function settleReference() {
        if (reference !== null && !reference.opening && !referenceLive(reference)) reference = null;
    }

    function activateReference(open, continuation) {
        const id = Notices.shownId;
        continuation.opening = true;
        // As SummonLayer.unmap, hide the native layer before its deferred
        // teardown, so the continuation cannot map under its keyboard hold.
        if (loader.item !== null) loader.item.visible = false;
        reference = continuation;
        const done = answer => {
            continuation.opening = false;
            if (answer !== "ok") {
                if (Notices.shownId === id && Notices.showingSettingsError) host.settingsOpenError = Reply.settingsFileOpenProblem(answer);
                if (host.reference === continuation) host.reference = null;
                console.warn("notices: reference " + answer);
            }
            else if (Notices.shownId === id && referenceLive(continuation)) host.reference = continuation;
            else if (host.reference === continuation) host.reference = null;
        };
        const answer = open(done);
        if (answer !== "ok") done(answer);
    }

    function openReference(page, tab) {
        const continuation = PageReference.file(page) === "" ? { kind: "window", id: Registry.managerId } : { kind: "editor" };
        activateReference(done => Plugins.openReference(page, tab, done), continuation);
    }

    function openConsentLink() {
        const consent = Notices.consent;
        if (consent === null || consent.link === null || consent.link === undefined) return;
        activateReference(done => Capabilities.tuis.edit(consent.link.path, consent.link.line, done), { kind: "editor" });
    }

    function openSettingsFile() {
        settingsOpenError = "";
        const file = Reply.settingsFileReference();
        openReference(file.page, file.tab);
    }

    Connections {
        target: Notices
        function onShownIdChanged() { host.reference = null; host.settingsOpenError = ""; }
    }

    function step(shown) {
        if (shown.run === null) return "";
        if (shown.run.updates.length === 0) return "Install";
        return shown.run.installs.length === 0 ? "Update" : "Install and update";
    }

    function actionLabel(shown) {
        if (shown.action !== null && shown.action.action === "retry") return "Try again without tests";
        const normal = step(shown);
        return normal === "Install" && ((Notices.failure !== null && Notices.failure.kind === "failed") || shown.packageFailure !== null) ? "Install again" : normal;
    }

    function failureLine(shown, failure) {
        switch (failure.kind) {
        case "failed":
            if (failure.reason === "launcher-missing") return Reply.line("refused: tui=core/requirements-install reason=launcher-missing");
            if (failure.reason === "launcher-failed") return "VGS could not open the setup window.";
            if (/^refused: (?:install|tui)=\S+ reason=busy$/.test(failure.reason)) return "Another installation is running. Wait for it to finish.";
            if (failure.reason.startsWith("refused: tui=")) return Reply.line(failure.reason);
            if (failure.reason === "unconfirmed" || failure.reason === "vanished") return "VGS could not confirm whether the last setup step finished.";
            return "The last " + (step(shown).toLowerCase() || "setup step") + " did not finish. VGS could not tell why.";
        case "unchanged":
            return failure.left.map(entry => leftLine(shown, entry)).join(" ");
        }
        throw new Error("notices: failure kind " + JSON.stringify(failure.kind) + " has no line");
    }

    function connectionFailure(reason) {
        if (reason === "") return "";
        if (reason.startsWith("reload")) return "hyprland.lua loads VGS, but Hyprland could not reload its settings. Check your configuration and choose Connect again.";
        if (reason.startsWith("wire")) return "VGS could not add the line to hyprland.lua. Check the file and choose Connect again.";
        return "VGS could not connect to Hyprland. It could not tell why. Choose Connect again.";
    }

    function leftLine(shown, entry) {
        switch (entry.kind) {
        case "missing":
            return entry.optional ? entry.name + " is optional. " + step(shown) + " left it out. " + shown.name + " works without it." : entry.name + " is still missing. Choose " + actionLabel(shown) + " to try again.";
        case "outdated":
            return entry.name + " is still at version " + entry.version + ". " + shown.name + " needs version " + entry.floor + " or later.";
        }
        throw new Error("notices: unchanged kind " + JSON.stringify(entry.kind) + " has no line");
    }

    // Each later entry names its manager; repeating it in the message adds nothing.
    function message(shown) {
        if (shown.packageFailure !== null) {
            const available = shown.packageFailure.retry !== null && shown.packageFailure.retry.state === "available";
            const consumed = shown.packageFailure.retry !== null && shown.packageFailure.retry.state === "consumed";
            return (consumed ? "The retry without tests for " + shown.packageFailure.package + " failed."
                : shown.packageFailure.package + " failed its package tests.") + " This build was not installed.\n"
                + (available ? "The second try skips the tests of this package and of other packages that it must build. A package that fails its tests can be broken. The downloaded files are still checked."
                    : shown.packageFailure.retry !== null ? "The second try already skipped the tests of this package and of the packages that it must build. The downloaded files were still checked. Install or update again to run the tests."
                    : "No retry without tests is available. Install or update again to run package tests and source checks.");
        }
        if (step(shown) !== "") return actionLabel(shown) + " opens a terminal and asks for your password.";
        if (shown.byHand.length > 0) return "Add these packages to your system configuration: " + shown.byHand.map(g => g.manager + " " + g.names.join(" ")).join(", ") + ".";
        if (shown.rows.some(row => row.state === "unavailable-architecture"))
            return "VGS cannot install the packages marked Not available. They do not support this computer.";
        if (Notices.detection === "failed") return "VGS could not find a package manager. Install the programs listed above with your system’s package manager.";
        return "VGS could not find packages for these programs. Check whether your system offers them.";
    }

    function consent() {
        if (Notices.showingSettingsError) return Notices.settingsErrorView;
        if (Notices.showingNewer) return Notices.newerView;
        if (Notices.showingRestart) return Notices.restartView;
        if (Notices.showingResetAsk) return Notices.resetView;
        if (Notices.showingResetDone) return Notices.resetDoneView;
        return Notices.showingConsent ? Notices.consent : null;
    }

    Loader {
        id: loader
        active: host.reference === null && ((Notices.view !== null && !Notices.installing) || host.consent() !== null) && Notices.screen !== null
        sourceComponent: OverlaySurface {
            id: win

            readonly property Item dialog: card
            readonly property Item scrim: wash
            readonly property var shown: Notices.view
            readonly property var consent: host.consent()
            readonly property bool consentMode: win.shown === null && win.consent !== null

            screen: Notices.screen
            placement: "center"
            inset: Theme.dialog.margin
            inputItems: [card]
            WlrLayershell.namespace: "vgs:notice"
            // Exclusive holds the keyboard for this visible lifetime; OnDemand
            // leaves it to the compositor (Quickshell 0.3.1):
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Wayland/WlrKeyboardFocus/
            // Hyprland 0.57 refocuses under the pointer after map and after an
            // Exclusive-to-OnDemand commit (LayerSurface.cpp:224-225,426-427).
            // Keep the card-only mask: keyboard ownership does not widen it.
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            // Outside `inputItems`, so the window's mask leaves it out and
            // its presses, hover and wheel go to what lies under it.
            Scrim {
                id: wash
            }

            Dialog {
                id: card
                anchors.centerIn: parent
                width: implicitWidth
                title: win.consentMode ? win.consent.title : win.shown.title
                message: win.consentMode ? win.consent.message : host.message(win.shown)
                actions: win.consentMode ? win.consent.actions : host.step(win.shown) !== "" ? [{ label: host.actionLabel(win.shown), role: "accept" }, { label: "Not now", role: "cancel" }] : [{ label: "Close", role: "cancel" }]
                busy: win.consentMode && win.consent.busy
                tabItems: card.tabStops()
                onAccepted: {
                    if (!win.consentMode) Notices.accept();
                    else if (Notices.showingSettingsError) host.openSettingsFile();
                    else if (Notices.showingRestart) Notices.restartShell();
                    else if (Notices.showingResetAsk) Notices.resetVgs();
                    else if (Notices.showingResetDone) Notices.restoreReset();
                    else Notices.answerConsent("accept");
                }
                onRejected: Notices.dismiss()
                onMessagePageActivated: (page, tab) => host.openReference(page, tab)

                function tabStops() {
                    const links = consentLines.visible ? consentLines.visibleChildren.filter(item => item.linked === true) : [];
                    return links.concat(KeyNavLogic.focusables(consentKeys));
                }

                Column {
                    id: consentLines
                    width: parent.width
                    spacing: Theme.dialog.gap
                    visible: win.consentMode && win.consent.lines.length > 0
                    Repeater {
                        model: win.consentMode ? win.consent.lines : []
                        LinkText {
                            required property var modelData
                            role: Theme.dialog.bodyRole
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: modelData
                            link: win.consent.link === null || win.consent.link === undefined ? "" : win.consent.link.text
                            onActivated: host.openConsentLink()
                            onPageActivated: (page, tab) => host.openReference(page, tab)
                        }
                    }
                }
                Column {
                    id: consentKeys
                    width: parent.width
                    spacing: Theme.stack.row
                    visible: win.consentMode && win.consent.keys !== undefined && win.consent.keys.length > 0
                    Label {
                        role: "subheader"
                        text: consentKeys.visible ? win.consent.keysTitle : ""
                    }
                    Repeater {
                        model: win.consentMode && win.consent.keys !== undefined ? win.consent.keys : []
                        Row {
                            required property var modelData
                            spacing: Theme.stack.inline
                            width: parent.width
                            KeyCaps {
                                id: shortcutCaps
                                shortcut: modelData.shortcut
                                anchors.verticalCenter: parent.verticalCenter
                                onPageActivated: (page, tab) => host.openReference(page, tab)
                            }
                            Label {
                                role: Theme.dialog.bodyRole
                                text: modelData.text
                                visible: !shortcutCaps.linked
                                width: parent.width - x
                                wrapMode: Text.Wrap
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                }
                GroupList {
                    id: entryList
                    visible: !win.consentMode
                    Repeater {
                        model: win.consentMode ? [] : win.shown.drawn
                        Column {
                            required property var modelData
                            width: entryList.width
                            spacing: Theme.field.gap
                            Row {
                                id: entryHead
                                width: parent.width
                                spacing: Theme.stack.inline
                                // A package or command name is case-sensitive,
                                // so the chip draws it as written.
                                Badge {
                                    width: Math.min(implicitWidth, entryHead.width - entryHead.spacing - entryState.width)
                                    text: modelData.chip
                                    tone: "neutral"
                                    size: "sm"
                                    verbatim: true
                                }
                                Badge {
                                    id: entryState
                                    text: modelData.badge.text
                                    tone: modelData.badge.tone
                                    size: "sm"
                                }
                            }
                            Repeater {
                                model: modelData.purposes
                                Label {
                                    required property string modelData
                                    role: "hint"
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    text: modelData
                                }
                            }
                            Label {
                                role: "hint"
                                width: parent.width
                                wrapMode: Text.Wrap
                                visible: modelData.later
                                text: "You can install this next, with " + modelData.manager + "."
                            }
                        }
                    }
                }
                Label {
                    role: Theme.dialog.bodyRole
                    width: parent.width
                    wrapMode: Text.Wrap
                    visible: Notices.showingSettingsError ? host.settingsOpenError !== "" : win.consentMode ? win.consent.failure !== "" : Notices.failure !== null
                    text: Notices.showingSettingsError ? host.settingsOpenError : win.consentMode ? host.connectionFailure(win.consent.failure) : win.shown !== null && Notices.failure !== null ? host.failureLine(win.shown, Notices.failure) : ""
                }
            }

            // Escape on the "VGS was reset" notice hides it for this run and
            // keeps the restore for the next start, while Keep the fresh start, its
            // cancel action, forgets it. The shortcut takes Escape before the
            // dialog's own Escape, which rejects.
            Shortcut {
                sequence: "Escape"
                enabled: win.consentMode && Notices.showingResetDone
                onActivated: Notices.hideResetDone()
            }

            Connections {
                target: Notices
                function onShownIdChanged() { card.forceActiveFocus(); }
            }
            Component.onCompleted: card.forceActiveFocus()
        }
    }
}
