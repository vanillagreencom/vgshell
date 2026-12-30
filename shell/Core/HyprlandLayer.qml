import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "PluginLogic.js" as Logic
import "HyprlandLayer.js" as Layer

// The one writer of the Hyprland layer: HyprlandLayer.js renders the theme's
// Hyprland appearance groups, each written while the user's Appearance
// values leave it to the theme or set it (Theme.appearanceState), the floating TUIs' window rules, a share of
// the output no smaller than a count of terminal cells and clamped by
// the bar's height and the window gutter, and every
// enabled plugin's `hyprland` manifest data, the input options with the
// touchpads Capabilities.hyprland reads, and this writes the text to
// `<stateDir>/hypr/vgs.lua`, only when its bytes change, then runs
// `hyprctl reload config-only`, which it also runs once at a start that
// wrote nothing, when hyprland.lua is wired. The radius group gets the highest monitor
// scale here, so grouped-window tab rounding can match scaled window corners.
// It renders again whenever the plugin set, the configuration or the theme
// changes, which covers enable, disable, rescan, a shell.json
// edit and a theme apply. After the first read and any needed write in a
// shell run, it probes hyprland.lua and raises the core notice before it wires the
// loading line. No plugin writes the file. shell.qml builds this only in
// the runner's shell. docs/architecture/hyprland.md.
//
// It also keeps the welcome-seen marker, `<stateDir>/welcome-seen`: the
// consent slot draws the welcome around the question until the user
// closes it once.
// PluginLogic.consentSlotView decides what the slot draws and
// PluginLogic.welcomeStep when the marker is written.
//
// HyprlandLayer.step decides every step; this runs each action it answers
// and feeds the result back, so the sequence is tested under node.
Scope {
    id: root

    readonly property string dir: Paths.stateDir + "/hypr"
    readonly property string path: dir + "/vgs.lua"
    readonly property string runner: Quickshell.shellDir + "/../bin/vgshell"
    readonly property string consentDir: Quickshell.env("XDG_RUNTIME_DIR") + "/vgshell/hypr"
    readonly property string consentDeclined: consentDir + "/consent-declined"
    readonly property string hyprlandSignature: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
    readonly property string welcomeSeen: Paths.stateDir + "/welcome-seen"
    // The sandbox Probe (scripts/smoke/Probe.qml) observes the reload
    // through this name. A Scope's `children` is append-only: Quickshell's
    // ReloadPropagator::data (src/core/reload.cpp, v0.3.1) gives it no count
    // or item read, and a nested smoke run on 2026-10-17 read it empty.
    readonly property Process reloadProcess: reloader

    // HyprlandLayer.step's state: the phase, the bytes on disk, and what
    // waits.
    property var machine: Layer.initialState()
    // One of PluginLogic.WELCOME_STATES.
    property string welcome: "reading"

    // PluginLogic.hyprlandSection for every enabled plugin.
    readonly property var sections: Registry.hyprlandSections
    // Both binds readings, answered for the latest reload: a re-read keeps
    // the last answer for the window, never for admission.
    readonly property bool bindSourcesReady: Capabilities.hyprland.foreignKeys !== null
        && Capabilities.hyprland.userBindRows !== null
        && !Capabilities.hyprland.bindsPending && !Capabilities.hyprland.userBindsPending
        && (Theme.glassStyle !== "clear" || !themeAppearance.layerGlass || Capabilities.hyprland.diagnosticsPending === 0)
    readonly property string bindRequest: Registry.scanned && Config.ready && bindSourcesReady
        ? JSON.stringify([Layer.requestedBindKeys(sections, Capabilities.hyprland.foreignKeys,
            Capabilities.hyprland.userBindRows), Capabilities.hyprland.keymapRevision]) : ""
    // Merge pairs, the keymap revision and foreign-key changes require a
    // new snapshot. Other edits reuse its facts only when the comparisons
    // that decide default admission are already answerable.
    readonly property string bindAdmission: bindRequest === "" ? ""
        : JSON.stringify([Layer.mergeKeys(sections), Capabilities.hyprland.keymapRevision, Capabilities.hyprland.foreignKeys])
    property var bindSnapshot: null
    // The failed snapshot a devices change asks to read again. ShortcutLabels
    // reads key names on the same devices change and may hold the resolver
    // first, so the retry stays due until a read replaces this snapshot; the
    // resolver's release asks again through onResolvingKeysChanged.
    property var bindRetry: null
    readonly property var bindLifetime: ({ active: true })
    readonly property var bindPlan: {
        if (!bindSourcesReady || bindSnapshot === null || bindSnapshot.admission !== bindAdmission
                || bindSnapshot.read.kind === "failed") return null;
        const read = bindSnapshot.read;
        const plan = Layer.resolveBinds(sections, read.identities, "admitted", Capabilities.hyprland.foreignKeys);
        // Enabling, rescanning or resetting a default can introduce a key
        // absent from the last successful snapshot. Use the judge's rows so
        // explicit choices, nulls, taken keys and plugin losers do not wait.
        // A refused map keeps the judge's established string-only policy.
        if (read.kind === "resolved") {
            for (const row of plan.sections) {
                for (const entry of row.binds) {
                    if (entry.kind !== "bound" || (row.section.chosenKeys || []).indexOf(entry.bind.shortcut) !== -1) continue;
                    const key = entry.bind.key;
                    if (Capabilities.hyprland.foreignKeys.some(foreign =>
                            key.substring(0, key.lastIndexOf("+")) === foreign.substring(0, foreign.lastIndexOf("+"))
                            && !(Layer.isPhysicalKey(key) && Layer.isPhysicalKey(foreign))
                            && (read.identities[key] === undefined || read.identities[foreign] === undefined)))
                        return null;
                }
            }
        }
        return plan;
    }
    readonly property bool touchpadsNeeded: Layer.wantsTouchpads(root.sections)
    readonly property bool coreInputsReady: Registry.scanned && Config.ready && Theme.fileState !== "pending"
    readonly property bool inputsReady: coreInputsReady
        && (!touchpadsNeeded || Capabilities.hyprland.touchpads !== null || Capabilities.hyprland.devicesFailure !== "")
    readonly property bool admissionReady: inputsReady && bindPlan !== null
    // While a plugin declares permissions, the whole layer renders only once
    // the layer on disk and Hyprland's permission record are read: the
    // block's first line, kept from the file on disk, tells whether Hyprland
    // launched with the block, and the record whether the user's own
    // configuration keeps it out (Layer.permissionLines). The layer itself
    // holds capability `hyprland` (Component.onCompleted), so the record's
    // read always runs; a failed read answers and renders the block withheld.
    readonly property bool permissionsWanted: Layer.permissionOwners(sections).length > 0
    readonly property bool permissionsReady: !permissionsWanted
        || (machine.onDisk !== undefined && Capabilities.hyprland.userPermissions !== null)
    readonly property string permissionMarker: Layer.permissionMarker(machine.onDisk)
    readonly property string permissionConsent: Layer.permissionConsent(machine.consent.phase)
    readonly property real highestMonitorScale: {
        let highest = 1;
        for (const screen of Quickshell.screens) {
            const monitor = Hyprland.monitorFor(screen);
            const screenScale = typeof screen.devicePixelRatio === "number" && isFinite(screen.devicePixelRatio) && screen.devicePixelRatio > 0 ? screen.devicePixelRatio : 1;
            const scale = monitor !== null && typeof monitor.scale === "number" && isFinite(monitor.scale) && monitor.scale > 0 ? monitor.scale : screenScale;
            highest = Math.max(highest, scale);
        }
        return highest;
    }
    // Each render's permissions rebuild the permission object via the permissionState
    // Binding below. Read only its bool verdict: it notifies only on value changes,
    // ending the loop (VGS-2560 run; Qt property change signals:
    // https://doc.qt.io/qt-6/qtqml-syntax-objectattributes.html#property-change-signals).
    readonly property bool layerGlassPermit: Capabilities.hyprland.layerGlassPermission.kind === "allowed"
    readonly property var themeAppearance: ({
        colours: {
            accent: Theme.palette.accent,
            border: Theme.color.border,
            borderSubtle: Theme.color.borderSubtle,
            surfaceRaised: Theme.color.surfaceRaised,
            onAccent: Theme.color.onAccent,
            text: Theme.color.text
        },
        hyprland: Theme.hyprland,
        glass: Theme.themeGlass.window,
        groups: Theme.appearanceState.hyprland,
        layerGlass: !Capabilities.hyprland.layerGlassUserFailed && (Capabilities.hyprland.layerGlassRequest.enabled === null ? Theme.appearanceState.values.layerGlass === true : Capabilities.hyprland.layerGlassRequest.enabled),
        layerGlassLoad: Capabilities.hyprland.layerGlassRequest.load !== false,
        layerGlassPermit: root.layerGlassPermit,
        layerGlassUser: Capabilities.hyprland.layerGlassUser,
        layerGlassConfigPath: Paths.configHome + "/hypr/hyprland.lua",
        // The Glass page's main switch and the style glass draws in, which
        // the layer glass preset follows.
        glassEnabled: Theme.appearanceState.values.glassEnabled,
        glassStyle: Theme.glassStyle,
        motionScale: Theme.motion.scale,
        tuiMargins: { bar: Theme.bar.height, gutter: Theme.size.window.gutter },
        tuiCell: { width: Math.ceil(terminalCell.averageCharacterWidth), height: Math.ceil(terminalCell.lineSpacing) },
        windowTopShare: Theme.size.window.topShare
    })
    // Layer.render's arguments, or null before its inputs are read.
    readonly property var renderInputs: coreInputsReady && permissionsReady && (!themeAppearance.layerGlass || themeAppearance.layerGlassUser !== "") ? [sections, themeAppearance, Theme.name, highestMonitorScale, Capabilities.hyprland.touchpads, Capabilities.hyprland.devicesFailure, Registry.monitorRuleOwnerId, admissionReady ? bindPlan : null,
        { instance: hyprlandSignature, marker: permissionMarker, consent: permissionConsent, user: Capabilities.hyprland.userPermissions }] : null
    // Assigned by renderLayer alone.
    property var rendered: null
    property var renderedInputs: null
    property int layerGlassRequestedCycle: 0
    readonly property var layerGlassRequest: Capabilities.hyprland.layerGlassRequest
    onLayerGlassRequestChanged: Qt.callLater(root.renderLayer)
    readonly property var publishedBindPlan: rendered === null ? null : rendered.plan
    // A display trial runs from its start until Keep, Revert, its deadline
    // or a failed start sets MonitorState's trial idle again: the machine
    // starts no write or reload in that time (Layer.step, `trial`). Its end
    // reaches the machine through renderLayer, after the turn that ended
    // it, so Keep's outputs write in that turn is in the text written.
    readonly property bool trialRunning: Capabilities.monitors.trialState.phase !== "idle"
    // MonitorState's reload hold, which stands while this layer holds
    // `monitors` (MonitorState.qml, layerHeld, with its REVISIT): the
    // machine holds every write and reload then (Layer.step, `fallback`).
    readonly property bool layerHeld: Capabilities.monitors.layerHeld
    // QML bindings track the requested inputs before the coalesced render
    // runs (https://quickshell.org/docs/v0.3.1/guide/qml-language).
    // A held/refused replacement must not certify the old rendered style.
    readonly property var layerGlassCandidate: !trialRunning && !layerHeld && admissionReady
        && renderInputs !== null && renderInputs === renderedInputs
        && (layerGlassRequest.generation === 0 || layerGlassRequest.cycle === layerGlassRequestedCycle)
        && Layer.currentLayerReadyForRead(machine, rendered.text) ? rendered.layerGlassApplication : null
    property int layerGlassVerification: 0
    property int layerGlassProbed: 0
    property bool layerGlassReloadObserved: false
    property var layerGlassProof: null
    readonly property var layerGlassApplication: layerGlassCandidate !== null && layerGlassProof !== null
        && layerGlassProof.candidate === layerGlassCandidate && layerGlassProof.reason === ""
        && layerGlassReloadObserved ? layerGlassProof : null
    readonly property string layerGlassProofState: machine.failure !== "" ? "writer"
        : layerGlassProof === null || layerGlassProof.candidate !== layerGlassCandidate ? "pending"
        : layerGlassProof.reason !== "" ? layerGlassProof.reason
        : Capabilities.hyprland.clearErrorsRevision === Capabilities.hyprland.keymapRevision && layerGlassReloadObserved ? "ready" : "reload"
    readonly property bool clearProofWanted: themeAppearance.layerGlass && themeAppearance.glassEnabled !== false
        && themeAppearance.glassStyle === "clear" && layerGlassRequest.load !== false
    property bool layerGlassReloadNeeded: false
    readonly property bool layerGlassReloadReady: layerGlassReloadNeeded && clearProofWanted && admissionReady
        && rendered !== null && renderInputs === renderedInputs && !trialRunning && !layerHeld
        && machine.phase === "idle" && !Layer.held(machine)
        && (machine.consent.phase === "wired" || (layerGlassProof !== null && layerGlassProof.reason === ""))
        && (machine.failure !== "" || Layer.currentLayerReadyForRead(machine, rendered.text))
    onLayerGlassCandidateChanged: invalidateLayerGlass()
    onClearProofWantedChanged: if (!clearProofWanted) layerGlassReloadNeeded = false
    onLayerGlassReloadReadyChanged: if (layerGlassReloadReady) Qt.callLater(root.verifyLayerGlassReload)

    function invalidateLayerGlass() {
        layerGlassProof = null;
        layerGlassVerification++;
        if (layerGlassCandidate !== null) Qt.callLater(root.verifyLayerGlass);
    }

    function verifyLayerGlass() {
        if (layerGlassReloadNeeded && machine.consent.phase === "wired") return;
        if (layerGlassCandidate === null || layerGlassVerification === layerGlassProbed || probe.running) return;
        layerGlassProbed = layerGlassVerification;
        probe.verification = { generation: layerGlassVerification, candidate: layerGlassCandidate, text: rendered.text };
        probe.running = true;
    }

    function currentVerification(request) {
        return request.generation === layerGlassVerification && request.candidate === layerGlassCandidate;
    }

    function verifyLayerGlassReload() {
        if (!layerGlassReloadReady) return;
        layerGlassReloadNeeded = false;
        // A stable writer can re-prove the same bytes. Recover a failed
        // writer through its normal read/write cycle before trying again.
        feed({ type: machine.failure !== "" || machine.consent.phase !== "wired" ? "force" : "verifyReload" });
    }

    // What `listPlugins` and the plugin manager report beside the manifest
    // errors, as { id, dir, error }: each bind a conflict skipped, each pad
    // the core refused, each plugin whose pads another defines and each
    // `keys` name no bind declares, under the plugin's id, and the last
    // failed step, under no id. Handed to the Registry, the one place both
    // read them.
    readonly property var problems: {
        const out = [];
        const manifests = Registry.manifests;
        const dirOf = id => Logic.hasOwn(manifests, id) ? manifests[id].__sourceDir : id;
        if (bindSnapshot !== null && bindSnapshot.read.kind === "failed")
            out.push({ id: "", dir: path, error: "hyprland: " + bindSnapshot.read.error });
        if (rendered !== null)
            for (const c of rendered.conflicts)
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: " + c.key + " for " + c.id + ":" + c.shortcut + " skipped: already bound by " + c.heldBy });
        if (rendered !== null)
            for (const c of rendered.appearanceConflicts)
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: appearance declaration ignored for " + c.id + ": already owned by " + c.heldBy });
        if (rendered !== null)
            for (const c of rendered.padConflicts)
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: pads of " + c.id + " skipped: already defined by " + c.heldBy });
        if (rendered !== null)
            for (const c of rendered.optionConflicts)
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: " + c.path + " for " + c.id + ":" + c.setting + " skipped: already set by " + c.heldBy });
        if (rendered !== null)
            for (const c of rendered.optionRefusals)
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: " + c.path + " for " + c.id + ":" + c.setting + " skipped: " + c.error });
        if (rendered !== null)
            for (const c of (rendered.monitorConflicts || []))
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: monitors of " + c.id + " skipped: already defined by " + c.heldBy });
        if (rendered !== null)
            for (const c of (rendered.monitorRefusals || []))
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: monitors for " + c.id + ":" + c.setting + " skipped: " + c.error });
        if (rendered !== null && rendered.permissions !== null && rendered.permissions.error !== "")
            out.push({ id: rendered.permissions.id, dir: dirOf(rendered.permissions.id), error: "hyprland: permission rules of " + rendered.permissions.id + " withheld: " + rendered.permissions.error });
        if (rendered !== null)
            for (const c of rendered.permissionConflicts)
                out.push({ id: c.id, dir: dirOf(c.id), error: "hyprland: permission rules of " + c.id + " skipped: already declared by " + c.heldBy });
        for (const section of sections)
            for (const refusal of section.padRefusals)
                out.push({ id: section.id, dir: dirOf(section.id), error: "hyprland: pad " + refusal.name + " of " + section.id + " skipped: " + refusal.error });
        for (const section of sections)
            for (const name of section.unknownKeys)
                out.push({ id: section.id, dir: dirOf(section.id), error: "hyprland: shell.json keys." + name + " names no bind of " + section.id });
        if (permissionsWanted && !permissionsReady)
            out.push({ id: "", dir: path, error: "hyprland: the layer waits for Hyprland's record of your permission rules" });
        if (machine.failure !== "")
            out.push({ id: "", dir: path, error: "hyprland: " + machine.failure });
        return out;
    }

    // One terminal cell as the shell estimates it, in logical pixels: the
    // floating TUIs' smallest size counts in it (HyprlandLayer.TUI_WINDOWS).
    // The shell reads no terminal's cell. Qt measures the user's terminal
    // font while one is set, the family the kitty and Ghostty theme targets
    // write, else the theme's mono family, at 16 px: 12 points at 96 dpi,
    // the size Ghostty 1.3.1 opens at (`font-size = 12` in `ghostty
    // +show-config --default --docs`). The width is the font's average
    // glyph width and the height "the distance from one base line to the
    // next" (https://doc.qt.io/qt-6/qml-qtquick-fontmetrics.html), each
    // rounded up to a whole pixel.
    //
    // The terminal's own cell differs from it by four things the shell
    // neither sets nor reads: the terminal's font size, as its ratio to 12
    // points (kitty 0.49.2 opens at 11, its options/definition.py); a cell
    // adjustment such as Ghostty's `adjust-cell-height`; the terminal's
    // rounding to whole device pixels (Ghostty takes "the nearest integer
    // pixel size" of a font size, the same documentation); and a family Qt
    // cannot find, which it measures as the replacement font its matching
    // selects (https://doc.qt.io/qt-6/qfont.html). A terminal with larger
    // cells than this opens with fewer cells than its class counts.
    //
    // themeAppearance reads both metrics, so a change of either family
    // renders the layer again.
    FontMetrics {
        id: terminalCell
        font.family: Theme.appearanceState.values.terminalFont || Theme.font.family.mono
        font.pixelSize: 16
    }

    Binding { target: Registry; property: "hyprlandProblems"; value: root.problems }
    Binding { target: Registry; property: "hyprlandBindPlan"; value: root.publishedBindPlan }
    // Pending or refused maps cannot turn an old global comparison into
    // a claim about freshly read foreign keys or a changed layout.
    Binding { target: Registry; property: "hyprlandKeyIdentities"; value: root.bindPlan !== null
        && root.bindPlan === root.publishedBindPlan ? root.publishedBindPlan.identities : null }
    // What the `hyprland` capability's reads compare against.
    Binding { target: Capabilities.hyprland; property: "written"; value: root.rendered === null ? [] : root.rendered.options }
    Binding { target: Capabilities.hyprland; property: "appearanceWritten"; value: root.rendered === null ? [] : root.rendered.appearance }
    Binding { target: Capabilities.hyprland; property: "optionConflicts"; value: root.rendered === null ? [] : root.rendered.optionConflicts }
    // Exclude registrations VGS owns even before the first admitted render,
    // and after suppressing a default still present in the loaded old layer.
    Binding { target: Capabilities.hyprland; property: "layerBinds"; value: Layer.boundDescriptions(Layer.resolveBinds(root.sections)) }
    Binding { target: Capabilities.hyprland; property: "permissionState"; value: root.rendered === null ? null : root.rendered.permissions }
    Binding { target: Capabilities.hyprland; property: "layerGlassApplication"; value: root.layerGlassApplication }
    Binding { target: Capabilities.hyprland; property: "layerGlassProof"; value: root.layerGlassProofState }
    Binding { target: Capabilities.monitors; property: "ownerId"; value: Registry.monitorRuleOwnerId }
    Binding { target: Capabilities.monitors; property: "layerWriting"; value: root.machine.phase === "writing" || root.machine.phase === "reloading" }
    Binding { target: Notices; property: "consent"; value: Logic.consentSlotView(root.machine.consent, root.welcome, Config.shipped, root.sections, root.publishedBindPlan) }
    Binding { target: Notices; property: "consentState"; value: root.machine.consent }
    Binding { target: Notices; property: "welcome"; value: root.welcome }

    Component.onCompleted: {
        // The publisher observes keymap changes even with no plugin holder.
        // The existing capability owner acquires and releases those reads.
        Capabilities.acquire("hyprland", "");
        Capabilities.acquire("monitors", "");
        Qt.callLater(root.resolveBindKeys);
        welcomeRead.running = true;
        if (trialRunning) feed({ type: "trial", running: true });
        feed({ type: "fallback", lit: layerHeld });
    }
    Component.onDestruction: {
        bindLifetime.active = false;
        Capabilities.release("monitors", "");
        Capabilities.release("hyprland", "");
    }

    onBindRequestChanged: {
        Qt.callLater(root.resolveBindKeys);
        if (rendered === null) Qt.callLater(root.renderLayer);
    }
    // A key edit can regroup the merge pairs without changing the keys read.
    onBindAdmissionChanged: Qt.callLater(root.resolveBindKeys)
    // A failed key read changes no render input, so a held first render
    // is asked again when any snapshot lands.
    onBindSnapshotChanged: if (rendered === null) Qt.callLater(root.renderLayer)

    Connections {
        target: Capabilities.hyprland
        // The socket provides no reload request id. Recheck even the
        // writer's own reloads, rather than pairing events by arrival order.
        function onConfigurationReloaded() {
            root.layerGlassReloadObserved = true;
            root.invalidateLayerGlass();
        }
        function onLayerGlassVerificationRequested(reload, retry) {
            if (!root.clearProofWanted) return;
            root.invalidateLayerGlass();
            // A late event from a failed writer reload is indistinguishable
            // from an outside reload. Only Check again may retry that failure.
            if (!retry && root.machine.failure !== "") return;
            if (reload || !root.layerGlassReloadObserved || root.machine.failure !== "")
                root.layerGlassReloadNeeded = true;
        }
        // QML property change signals are ordinary signals. Coalesce requests
        // after the current resolver callback has settled its publication:
        // https://quickshell.org/docs/v0.3.1/guide/qml-language
        function onResolvingKeysChanged() {
            if (!Capabilities.hyprland.resolvingKeys) Qt.callLater(root.resolveBindKeys);
        }
        // A failed read is asked again only when the devices it read change:
        // a count change or a layout switch. configreloaded already advances
        // the revision.
        function onDevicesChanged() {
            if (root.bindSnapshot !== null && root.bindSnapshot.read.kind === "failed") {
                root.bindRetry = root.bindSnapshot;
                Qt.callLater(root.resolveBindKeys);
            }
        }
    }

    function resolveBindKeys() {
        const request = bindRequest;
        const admission = bindAdmission;
        if (request === "" || (bindSnapshot !== null && bindSnapshot.request === request && bindSnapshot.admission === admission
                && bindSnapshot !== bindRetry)
                || Capabilities.hyprland.resolvingKeys) return;
        const keys = Layer.requestedBindKeys(sections, Capabilities.hyprland.foreignKeys, Capabilities.hyprland.userBindRows);
        const lifetime = bindLifetime;
        if (keys.length === 0) {
            bindSnapshot = { request: request, admission: admission, read: { kind: "resolved", identities: ({}) } };
            return;
        }
        Capabilities.hyprland.resolveKeys(keys, answer => {
            if (!lifetime.active) return;
            if (request !== root.bindRequest || admission !== root.bindAdmission) { Qt.callLater(root.resolveBindKeys); return; }
            const read = Layer.bindIdentities(keys, answer);
            // A superseded read records no failure, and a failure it was
            // retrying no longer stands, so the early return above admits
            // the read that follows: the resolver's release always reaches
            // onResolvingKeysChanged, possibly in a later turn.
            if (read.kind === "superseded") {
                if (root.bindSnapshot !== null && root.bindSnapshot.read.kind === "failed") root.bindSnapshot = null;
                return;
            }
            root.bindSnapshot = { request: request, admission: admission, read: read };
            if (read.kind === "failed") console.error("hyprland: " + read.error);
        });
    }

    onTrialRunningChanged: {
        if (trialRunning) feed({ type: "trial", running: true });
        else Qt.callLater(root.renderLayer);
    }
    onLayerHeldChanged: feed({ type: "fallback", lit: layerHeld })

    Connections {
        target: Notices
        function onConsentAnswered(answer) {
            switch (answer) {
            case "connect":
                root.feed({ type: "connect" });
                break;
            case "decline":
                root.feed({ type: "decline" });
                break;
            case "close":
                break;
            default:
                throw new Error("HyprlandLayer: consent answer " + JSON.stringify(answer) + " is not known");
            }
            root.welcomeFeed({ type: "answer", answer: answer });
        }
    }

    // A theme change moves several render inputs one after another in one
    // turn, and Config's Appearance text reaches Theme inside the turn that
    // changes it (Config's Binding, ThemeSource.onUserTextChanged), so a
    // render made part way through that turn holds a theme half applied.
    // Qt.callLater runs renderLayer once the engine is back in the event
    // loop, and calls it once however often it is asked in that turn
    // (https://doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method), so one
    // change renders once and only the settled text is written.
    onRenderInputsChanged: Qt.callLater(root.renderLayer)

    function renderLayer() {
        // First publish core helpers and non-shortcut section work without
        // key admission. Later pending or failed replacements retain the
        // whole admitted object, including its readback and held strokes.
        if (renderInputs === null || holdsFirstRender() || (!admissionReady && rendered !== null
                && rendered.plan.phase === "admitted")) {
            feed({ type: "trial", running: trialRunning });
            return;
        }
        const inputs = renderInputs;
        rendered = Layer.render.apply(null, inputs);
        renderedInputs = inputs;
        feed({ type: "trial", running: trialRunning });
        if (layerGlassRequest.generation !== 0 && layerGlassRequest.cycle !== layerGlassRequestedCycle) {
            layerGlassRequestedCycle = layerGlassRequest.cycle;
            feed({ type: "force" });
        } else feed({ type: "render" });
    }

    // A start over a layer already on disk writes nothing until its keys
    // are admitted, so it never replaces that file and its binds with a core
    // file. A failed read keeps holding until a reload or a devices change
    // reads again. Unread or failed bind sources hold an existing disk layer
    // as well; they cannot establish which defaults the user leaves free.
    // A core file this run wrote is not an inherited layer: its reload
    // must still reach the consent probe while keys remain pending.
    function holdsFirstRender() {
        return (rendered === null || rendered.plan.phase === "core") && typeof machine.onDisk === "string"
            && !machine.reloaded && bindPlan === null;
    }

    // Write the layer and reload Hyprland now, whatever the bytes, reading
    // the file first so one removed by hand is written again. A request made
    // while a step runs waits for it. Retry an unread configerrors reply
    // before the retry may replace the current shortcut plan.
    function render() {
        const diagnostic = Capabilities.hyprland.configErrorsState;
        if (diagnostic.kind === "unread") Capabilities.hyprland.retryConfigErrors();
        if (diagnostic.error !== "") return diagnostic.error;
        if (!admissionReady) return "refused: hyprland=pending";
        feed({ type: "force" });
        return "ok";
    }

    function feed(event) {
        const before = machine;
        // The disk read may finish after a core-only render. With an existing
        // layer, wait for admission rather than writing those provisional
        // bytes from the loaded callback. QML bindings track these properties:
        // https://quickshell.org/docs/v0.3.1/guide/qml-language
        const existing = !machine.reloaded && (event.type === "loaded" ? typeof event.content === "string" : typeof machine.onDisk === "string");
        const text = rendered === null || (existing && !admissionReady && rendered.plan.phase === "core") ? null : rendered.text;
        const next = Layer.step(machine, event, text);
        machine = next.state;
        if (machine.failure !== "" && machine.failure !== before.failure) console.error("hyprland: " + machine.failure);
        if (machine.consent !== before.consent) welcomeFeed({ type: "consent", before: before.consent, after: machine.consent });
        perform(next.action);
        if (machine.phase === "idle" && next.action === "none" && machine.failure !== "" && !Layer.held(machine)
                && layerGlassRequest.generation !== 0 && layerGlassRequest.cycle === layerGlassRequestedCycle)
            Capabilities.hyprland.layerGlassLayerDone(layerGlassRequest.generation, layerGlassRequestedCycle, themeAppearance.layerGlass, machine.failure);
    }

    function welcomeFeed(event) {
        const next = Logic.welcomeStep(welcome, event);
        welcome = next.welcome;
        if (next.write) welcomeWrite.running = true;
    }

    // A read or write asked from the view's own result handler would be
    // lost, so both start once the handler returns.
    function perform(action) {
        switch (action) {
        case "none": return;
        case "read": Qt.callLater(() => file.reload()); return;
        case "mkdir": mkdir.running = true; return;
        case "write": Qt.callLater(() => file.setText(root.machine.pending)); return;
        case "probe": probe.running = true; return;
        case "checkDecline": markerCheck.running = true; return;
        case "ask": return;
        case "decline": markerWrite.running = true; return;
        case "wire": wire.running = true; return;
        case "reload":
            reloader.layerGlassGeneration = layerGlassRequest.generation;
            reloader.layerGlassCycle = layerGlassRequestedCycle;
            reloader.layerGlassEnabled = themeAppearance.layerGlass;
            reloader.layerGlassText = machine.onDisk;
            reloader.clearReload = clearProofWanted ? Capabilities.hyprland.beginClearReload() : 0;
            if (reloader.clearReload !== 0) layerGlassReloadNeeded = false;
            reloader.running = true;
            return;
        }
        throw new Error("HyprlandLayer: unknown action " + JSON.stringify(action));
    }

    FileView {
        id: file
        path: root.path
        watchChanges: false
        atomicWrites: true
        // SIGTERM ends the shell with no handler run, so a write left to
        // the worker thread would be lost with it.
        blockWrites: true
        printErrors: false
        onLoaded: root.feed({ type: "loaded", content: text() })
        onLoadFailed: error => root.feed({ type: "loadFailed", notFound: error === FileViewError.FileNotFound, detail: "path=" + root.path + " error=" + error })
        onSaved: root.feed({ type: "saved" })
        onSaveFailed: error => root.feed({ type: "saveFailed", failure: "write=failed path=" + root.path + " error=" + error })
    }

    // Notification only: the existing `hypr state` probe still decides
    // wiring. FileView.fileChanged also covers atomic file replacement.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/FileView/#signal.fileChanged
    FileView {
        path: root.themeAppearance.layerGlass ? Paths.configHome + "/hypr/hyprland.lua" : ""
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: {
            root.layerGlassReloadObserved = false;
            root.invalidateLayerGlass();
        }
    }

    Process {
        id: mkdir
        command: ["mkdir", "-p", "--", root.dir]
        property var completion: null
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            root.feed({ type: "mkdirDone", failure: done !== null && done.code === 0 ? "" : "mkdir=failed path=" + root.dir + (done === null ? " start=failed" : " status=" + done.code) });
        }
    }

    Process {
        id: wire
        command: [root.runner, "hypr", "wire"]
        property var completion: null
        stdout: StdioCollector { id: wireOut }
        stderr: StdioCollector { id: wireErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const said = (wireOut.text + wireErr.text).trim();
            let failure = "";
            if (done === null) failure = "wire-start=failed";
            else if (done.code !== 0) failure = "wire=failed status=" + done.code + (said === "" ? "" : " " + said);
            if (failure === "") console.info("hyprland: consent: " + said);
            else console.error("hyprland: " + failure);
            root.feed({ type: "wireDone", failure: failure });
        }
    }

    Process {
        id: probe
        command: verification === null ? [root.runner, "hypr", "state"] : [root.runner, "hypr", "state", "--layer-glass"]
        property var completion: null
        property var verification: null
        stdout: StdioCollector { id: probeOut }
        stderr: StdioCollector { id: probeErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const said = (probeOut.text + probeErr.text).trim();
            const request = verification;
            verification = null;
            if (request !== null) {
                if (root.currentVerification(request)) {
                    const reason = done !== null && done.code === 0
                        ? Layer.layerGlassFilesReason(request.text, probeOut.text, Capabilities.hyprland.activeDefaultConfig, Capabilities.hyprland.mainMatches) : "probe";
                    root.layerGlassProof = { candidate: request.candidate, style: request.candidate.style, reason: reason };
                }
                Qt.callLater(root.verifyLayerGlass);
                return;
            }
            let failure = "";
            let answer = "";
            const m = /^ok hypr=(wired|unwired|absent) path=/.exec(probeOut.text.trim());
            if (done === null) failure = "probe-start=failed";
            else if (done.code !== 0) failure = "probe=failed status=" + done.code + (said === "" ? "" : " " + said);
            else if (m === null) failure = "probe=unreadable reply=" + JSON.stringify(probeOut.text.trim());
            else answer = m[1];
            root.feed({ type: "probeDone", answer: answer, failure: failure });
            Qt.callLater(root.verifyLayerGlass);
        }
    }

    Process {
        id: markerCheck
        command: ["bash", "-c", "if [[ ! -e \"$1\" ]]; then echo absent; exit 0; fi; cat -- \"$1\"", "vgs-hypr-consent", root.consentDeclined]
        property var completion: null
        stdout: StdioCollector { id: markerOut }
        stderr: StdioCollector { id: markerCheckErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const text = markerOut.text.trim();
            const why = markerCheckErr.text.trim();
            const failure = done !== null && done.code === 0 ? "" : "decline-marker-read=failed path=" + root.consentDeclined + (done === null ? " start=failed" : " status=" + done.code) + (why === "" ? "" : " stderr=" + JSON.stringify(why));
            root.feed({ type: "declineChecked", declined: failure === "" && text === root.hyprlandSignature, failure: failure });
        }
    }

    Process {
        id: markerWrite
        command: ["bash", "-c", "[[ -n \"$3\" ]] || exit 3; mkdir -p -- \"$1\" && printf '%s\n' \"$3\" > \"$2\"", "vgs-hypr-consent", root.consentDir, root.consentDeclined, root.hyprlandSignature]
        property var completion: null
        stderr: StdioCollector { id: markerErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const why = markerErr.text.trim();
            const failure = done !== null && done.code === 0 ? "" : "decline-marker-write=failed path=" + root.consentDeclined + (done === null ? " start=failed" : " status=" + done.code) + (why === "" ? "" : " stderr=" + JSON.stringify(why));
            if (failure !== "") console.error("hyprland: " + failure);
            root.feed({ type: "declineDone", failure: failure });
        }
    }

    // A read that cannot run shows no welcome: the plain question still
    // asks, and the log names the failure.
    Process {
        id: welcomeRead
        command: ["bash", "-c", "if [[ -e \"$1\" ]]; then echo seen; else echo unseen; fi", "vgs-welcome", root.welcomeSeen]
        property var completion: null
        stdout: StdioCollector { id: welcomeReadOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const said = welcomeReadOut.text.trim();
            const read = done !== null && done.code === 0 && (said === "seen" || said === "unseen");
            if (!read) console.error("welcome: marker-read=failed path=" + root.welcomeSeen + (done === null ? " start=failed" : " status=" + done.code + " reply=" + JSON.stringify(said)));
            root.welcomeFeed({ type: "read", seen: !read || said === "seen" });
        }
    }

    // A write that fails leaves the welcome closed for this run and shows
    // it again at the next start.
    Process {
        id: welcomeWrite
        command: ["bash", "-c", "mkdir -p -- \"${1%/*}\" && : >\"$1\"", "vgs-welcome", root.welcomeSeen]
        property var completion: null
        stderr: StdioCollector { id: welcomeWriteErr }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const why = welcomeWriteErr.text.trim();
            if (done === null || done.code !== 0) console.error("welcome: marker-write=failed path=" + root.welcomeSeen + (done === null ? " start=failed" : " status=" + done.code) + (why === "" ? "" : " stderr=" + JSON.stringify(why)));
        }
    }

    Process {
        id: reloader
        property int layerGlassGeneration: 0
        property int layerGlassCycle: 0
        property bool layerGlassEnabled: false
        property string layerGlassText: ""
        property int clearReload: 0
        command: ["hyprctl", "reload", "config-only"]
        property var completion: null
        stdout: StdioCollector { id: reloadOut }
        onExited: (code, status) => { completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const done = completion;
            completion = null;
            const reply = reloadOut.text.trim();
            let failure = "";
            if (done === null) failure = "reload-start=failed";
            else if (done.code !== 0 || reply !== "ok") failure = "reload=failed status=" + done.code + " reply=" + JSON.stringify(reply);
            const generation = layerGlassGeneration;
            const cycle = layerGlassCycle;
            const enabled = layerGlassEnabled;
            const exact = root.machine.onDisk === layerGlassText && root.rendered !== null && root.rendered.text === layerGlassText;
            const proof = clearReload;
            if (proof !== 0) Capabilities.hyprland.finishClearReload(proof, exact && failure === "");
            root.feed({ type: "reloadDone", failure: failure });
            if (exact) Capabilities.hyprland.layerGlassLayerDone(generation, cycle, enabled, failure);
        }
    }
}
