pragma Singleton
import QtQml

// ShortcutRegistry's core registrations use this dependency at startup.
// The key-read tests exercise no name validation or native registration.
// `hyprland` and `monitors` hold the members the Hyprland layer reads and
// writes on the real providers.
QtObject {
    readonly property QtObject sessionLock: QtObject {
        property bool locked: false
        function sessionProvider(ctx) { return { locked: locked }; }
    }

    readonly property QtObject hyprland: QtObject {
        property int keymapRevision: 0
        property var foreignKeys: []
        property var userBindRows: []
        property bool bindsPending: false
        property bool userBindsPending: false
        property bool resolvingKeys: false
        property var pendingKeys: null
        property var devices: null
        function resolveKeys(keys, done) {
            pendingKeys = { keys: keys, done: done };
            resolvingKeys = true;
        }
        function finishKeys(answer) {
            const pending = pendingKeys;
            pendingKeys = null;
            resolvingKeys = false;
            pending.done(answer);
        }
        property var touchpads: null
        property string devicesFailure: ""
        property var written: []
        property var appearanceWritten: []
        property var optionConflicts: []
        property var layerBinds: []
        property var permissionState: null
        property var userPermissions: null
        property var layerGlassRequest: ({ generation: 0, enabled: null })
        property string layerGlassUser: ""
        property bool layerGlassUserFailed: false
        property var layerGlassPermission: ({ kind: "unread", reason: "" })
        property var layerGlassApplication: null
        property bool activeDefaultConfig: false
        property string layerGlassProof: "pending"
        property var configErrorsState: ({ kind: "clean", error: "", reason: "" })
        property int diagnosticsPending: 0
        property int clearErrorsRevision: -1
        property int clearReloads: 0
        signal configurationReloaded()
        signal layerGlassVerificationRequested(bool reload, bool retry)
        function beginClearReload() { return ++clearReloads; }
        function finishClearReload(serial, ok) {}
        function layerGlassLayerDone(generation, cycle, enabled, failure) {}
    }
    readonly property QtObject monitors: QtObject {
        property string ownerId: ""
        property var trialState: ({ phase: "idle", token: "", deadline: 0, failure: "" })
        // No hold, so the layer writes and reloads freely.
        property bool layerHeld: false
        property bool layerWriting: false
    }

    function checkName(kind, name) {}
    // The `hyprland` holds alone: the layer also holds `monitors`.
    property int publisherHolds: 0
    function acquire(name, id) { if (name === "hyprland") publisherHolds++; }
    function release(name, id) { if (name === "hyprland") publisherHolds--; }
}
