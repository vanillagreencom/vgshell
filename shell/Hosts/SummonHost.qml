import QtQuick
import Quickshell
import qs.Core
import qs.Commons
import "../Core/HyprlandLayer.js" as Layer
import "../Core/Dispatch.js" as Dispatch

// Keep one surface per plugin id; reopening delivers a new payload.
// Unmap layers before deferred teardown, but let anchored popups finish
// their close motion before close() can clear their content.
// holdsHide() lets a plugin ask what to do with work that hiding would lose.
Scope {
    id: host

    required property string kind

    // Ids open now, the Variants model, replaced whole on every change.
    property var openIds: []
    // id -> { payloadJson, anchor, screen, presentation, zone }: each
    // summon's intent. `zone` is the bar section the opening summon's
    // payload names (PluginLogic.summonZone), kept while the surface stays
    // open, so a later summon that hands it a new payload leaves it where
    // it opened.
    property var requests: ({})
    // id -> the built instance, set when its slot builds.
    property var instances: ({})
    // id -> function() that focuses that instance's host slot.
    property var focusers: ({})
    // id -> function() that reads an application window's Hyprland
    // address, "" until Compositor binds it.
    property var addressReaders: ({})
    // id -> function() that starts an anchored popup's host-close motion.
    property var closers: ({})
    // id -> function() that cancels that close motion for a new open.
    property var reopeners: ({})
    // id -> function() that reads whether an anchored popup is closing.
    property var closingReaders: ({})
    // Non-default first-open results, read and consumed by summon.
    property var openResults: ({})

    // `id` is being dropped and its state is still whole: a layer surface
    // takes itself off the screen here.
    signal dropping(string id)

    Component.onCompleted: Plugins.registerHost(kind, host)

    // Open `id`, or hand an open one the new payload. `origin` is null for
    // an IPC summon, { anchor, screen } from a plugin, or Open's
    // { presentation }. The anchor's window owns a popup.
    function summon(id, payloadJson, origin) {
        const done = origin ? origin.openDone : undefined;
        const presentation = origin ? origin.presentation : undefined;
        const anchored = !!(origin && origin.anchor);
        if (PluginLogic.hasOwn(instances, id)
                && PluginLogic.summonSurface(kind, requests[id].anchored, requests[id].presentation)
                    !== PluginLogic.summonSurface(kind, anchored, presentation)) {
            const instance = instances[id];
            if (typeof instance.holdsHide === "function" && instance.holdsHide()) return "refused: held=" + id;
            // Drop the old presentation before building its replacement.
            // The entry's dropped latch prevents deferred Variants teardown
            // from reading the new request and building a second surface.
            drop(id);
        } else if (PluginLogic.hasOwn(instances, id)) {
            const next = Object.assign({}, requests);
            next[id] = Object.assign({}, requests[id], { payloadJson: payloadJson });
            requests = next;
            const wasClosing = PluginLogic.hasOwn(closingReaders, id) && closingReaders[id]();
            if (wasClosing && PluginLogic.hasOwn(reopeners, id)) reopeners[id]();
            const reply = callOpen(id, instances[id], payloadJson, done);
            if (reply !== null) {
                // A reused window can defer completion behind its edit prompt.
                focusOpen(id);
                return reply;
            }
            drop(id);
            return "refused: open-failed=" + id;
        }
        const screen = origin && origin.screen ? origin.screen : Compositor.focusedScreen();
        if (screen === null) return "refused: screen=none";
        const next = Object.assign({}, requests);
        next[id] = {
            payloadJson: payloadJson,
            anchor: origin ? origin.anchor : null,
            anchored: anchored,
            presentation: presentation,
            screen: screen,
            zone: PluginLogic.summonZone(payloadJson),
            returnFocus: origin && origin.returnFocus ? origin.returnFocus : null,
            returnFocusWasVisual: !!(origin && origin.returnFocusWasVisual)
        };
        requests = next;
        openIds = openIds.concat([id]);
        if (!PluginLogic.hasOwn(instances, id)) {
            drop(id);
            return "refused: build-failed=" + id;
        }
        const reply = PluginLogic.hasOwn(openResults, id) ? openResults[id] : "ok";
        if (reply === null) {
            drop(id);
            return "refused: open-failed=" + id;
        }
        if (reply !== "ok") {
            const results = Object.assign({}, openResults);
            delete results[id];
            openResults = results;
        } else if (done !== undefined) done(reply);
        return reply;
    }

    function hide(id) {
        const instance = instances[id];
        if (instance && typeof instance.holdsHide === "function" && instance.holdsHide()) return "refused: held=" + id;
        if (PluginLogic.hasOwn(closers, id)) {
            closers[id]();
            return "ok";
        }
        drop(id);
        return "ok";
    }

    // A popup's keyboard grab is seat-wide, including when its action
    // opens an existing window on another output. Yield every anchored
    // panel/menu, plus layers on the target output, through normal hide.
    // Hyprland v0.57.0 CFocusState::rawSurfaceFocus rejects a surface
    // outside m_seatGrab (src/desktop/state/FocusState.cpp).
    function yieldToWindow(screen) {
        for (const id of openIds.slice()) {
            const request = requests[id];
            if (PluginLogic.summonSurface(kind, request.anchored, request.presentation) !== "window"
                    && (request.anchored || request.screen === screen)) hide(id);
        }
    }

    function callOpen(id, instance, payloadJson, done) {
        try {
            const reply = done === undefined ? instance.open(payloadJson) : instance.open(payloadJson, done);
            return typeof reply === "string" ? reply : "ok";
        } catch (e) {
            console.error("summon host: " + id + " open() failed: " + e.message);
            return null;
        }
    }

    // Each toggle logs the branch it takes, once, as `summon host: toggle
    // <id> <summon|hide|raise|refused|ignored> reason=<why>`, and a toggle
    // that asks Hyprland for the stacking first logs `read` as it asks: the
    // smoke rows read these to tell a judged hide or raise from a click that
    // took another branch, a read that never answered, or a click that
    // never reached the host.
    function toggleDecision(id, action, reason) {
        console.info("summon host: toggle " + id + " " + action + " reason=" + reason);
    }

    function toggle(id, payloadJson, origin) {
        if (PluginLogic.hasOwn(instances, id) && PluginLogic.hasOwn(closingReaders, id) && closingReaders[id]()) {
            toggleDecision(id, "summon", "closing");
            return summon(id, payloadJson, origin);
        }
        if (!PluginLogic.hasOwn(instances, id)) {
            toggleDecision(id, "summon", "no-instance");
            return summon(id, payloadJson, origin);
        }
        // A window with no bound address, still mapping or refused by
        // Compositor, cannot be judged and hides as before, as do panels,
        // menus and layers.
        const address = PluginLogic.hasOwn(addressReaders, id) ? addressReaders[id]() : "";
        if (address === "") {
            toggleDecision(id, "hide", "no-address");
            return hide(id);
        }
        const instance = instances[id];
        // Shell IPC and service calls have no surface origin and must
        // return a hold synchronously. A bar click must read stacking
        // first: holdsHide() would open a prompt instead of raising.
        if (origin === null && typeof instance.holdsHide === "function" && instance.holdsHide()) {
            toggleDecision(id, "refused", "held");
            return "refused: held=" + id;
        }
        toggleDecision(id, "read", "stacking address=" + address);
        Compositor.readWindows(state => toggleRead(id, instance, address, state));
        return "ok";
    }

    // An application window out of view, on a workspace no monitor shows
    // or under another floating window such as a held task terminal, is
    // raised with its page and edits kept; one in front hides
    // (Dispatch.windowInFront). Keyboard focus alone is no proof:
    // follow_mouse gives it to a tiled window the pointer crosses. An
    // unread stacking still attempts a hide and logs the failed read.
    // The mapped toggle already acknowledged the request. A hold found
    // here answers with the plugin's prompt.
    function toggleRead(id, instance, address, state) {
        if (instances[id] !== instance) {
            toggleDecision(id, "ignored", "instance-replaced");
            return;
        }
        const view = state.ok ? Dispatch.windowInFront(state.clients, state.monitors, address) : state;
        if (view.ok && !view.front) {
            toggleDecision(id, "raise", "not-in-front address=" + address);
            focusOpen(id);
            return;
        }
        const reply = hide(id);
        if (!view.ok) console.warn("summon host: toggle " + id + " " + (reply === "ok" ? "hide" : "refused") + " reason=unread " + view.error);
        else if (reply === "ok") toggleDecision(id, "hide", "in-front address=" + address);
        else toggleDecision(id, "refused", "held");
    }

    function navigate(direction) {
        if (host.kind !== "overlay") return "ignored";
        if (Layer.overlayCaptureDirections().indexOf(direction) === -1)
            return "refused: direction=" + JSON.stringify(direction);
        if (openIds.length === 0) return "ignored";
        const id = openIds[openIds.length - 1];
        const instance = instances[id];
        if (instance && typeof instance.navigate === "function") {
            instance.navigate(direction);
            return "ok";
        }
        return "ignored";
    }

    function built(id, instance) {
        const next = Object.assign({}, instances);
        next[id] = instance;
        instances = next;
        const reply = callOpen(id, instance, requests[id].payloadJson);
        if (reply === "ok") return true;
        const results = Object.assign({}, openResults);
        results[id] = reply;
        openResults = results;
        if (reply !== null) return true;
        Qt.callLater(() => {
            if (host.instances[id] === instance) host.drop(id);
        });
        return false;
    }

    function focusOpen(id) {
        if (PluginLogic.hasOwn(focusers, id)) focusers[id]();
    }

    function rememberFocuser(id, focus) {
        const next = Object.assign({}, focusers);
        next[id] = focus;
        focusers = next;
    }

    function rememberAddressReader(id, read) {
        const next = Object.assign({}, addressReaders);
        next[id] = read;
        addressReaders = next;
    }

    function rememberHostClose(id, close, reopen, isClosing) {
        const nextClosers = Object.assign({}, closers);
        nextClosers[id] = close;
        closers = nextClosers;
        const nextReopeners = Object.assign({}, reopeners);
        nextReopeners[id] = reopen;
        reopeners = nextReopeners;
        const nextClosingReaders = Object.assign({}, closingReaders);
        nextClosingReaders[id] = isClosing;
        closingReaders = nextClosingReaders;
    }

    function drop(id) {
        if (openIds.indexOf(id) === -1) return;
        dropping(id);
        const nextInstances = Object.assign({}, instances);
        delete nextInstances[id];
        instances = nextInstances;
        const nextFocusers = Object.assign({}, focusers);
        delete nextFocusers[id];
        focusers = nextFocusers;
        const nextAddressReaders = Object.assign({}, addressReaders);
        delete nextAddressReaders[id];
        addressReaders = nextAddressReaders;
        const nextClosers = Object.assign({}, closers);
        delete nextClosers[id];
        closers = nextClosers;
        const nextReopeners = Object.assign({}, reopeners);
        delete nextReopeners[id];
        reopeners = nextReopeners;
        const nextClosingReaders = Object.assign({}, closingReaders);
        delete nextClosingReaders[id];
        closingReaders = nextClosingReaders;
        if (PluginLogic.hasOwn(openResults, id)) {
            const results = Object.assign({}, openResults);
            delete results[id];
            openResults = results;
        }
        openIds = openIds.filter(o => o !== id);
        const nextRequests = Object.assign({}, requests);
        delete nextRequests[id];
        requests = nextRequests;
    }

    Variants {
        model: host.openIds

        Scope {
            id: entry

            required property string modelData
            // An entry is dropped once it loses its request, and never
            // builds again. Quickshell deletes an entry its model dropped
            // on a later turn of the event loop (Variants::updateVariants
            // calls deleteLater, src/core/variants.cpp), so until then it
            // still reads `requests`. A summon of its id handled before
            // that turn, such as a shortcut pressed again while drop() ran,
            // would hand it the new request, and it would build a second
            // surface beside the new entry's. The latch is set from
            // `held`, whose binding does not read it: set from a handler of
            // `request`, it would update that binding inside its own
            // update, which Qt logs as a binding loop.
            property bool dropped: false
            readonly property var held: host.requests[modelData]
            onHeldChanged: if (held === undefined) dropped = true
            readonly property var request: dropped ? undefined : held
            readonly property bool live: Registry.slotKey(modelData) !== ""
            onLiveChanged: if (!live) Qt.callLater(() => host.drop(entry.modelData))

            Loader {
                active: entry.request !== undefined
                sourceComponent: {
                    if (!entry.request) return null;
                    const surface = PluginLogic.summonSurface(host.kind, entry.request.anchored, entry.request.presentation);
                    return surface === "window" ? appWindow : surface === "popup" ? popup : layer;
                }
            }

            Component {
                id: appWindow
                AppWindow {
                    id: appWindowSurface
                    pluginId: entry.modelData
                    kind: host.kind
                    request: entry.request
                    onBuilt: instance => {
                        host.rememberFocuser(entry.modelData, () => focusInitial());
                        host.rememberAddressReader(entry.modelData, () => {
                            const record = Compositor.windowRecord(appWindowSurface);
                            return record !== null && record.state.phase === "bound" ? record.state.address : "";
                        });
                        if (host.built(entry.modelData, instance)) focusInitial();
                    }
                    onDismissed: Qt.callLater(() => host.drop(entry.modelData))
                }
            }

            Component {
                id: popup
                SummonPopup {
                    id: popupSurface
                    pluginId: entry.modelData
                    kind: host.kind
                    request: entry.request
                    onBuilt: instance => {
                        host.rememberFocuser(entry.modelData, () => focusInitial());
                        host.rememberHostClose(entry.modelData, () => popupSurface.closeFromHost(), () => popupSurface.reopenFromHost(), () => popupSurface.closing);
                        if (host.built(entry.modelData, instance)) focusInitial();
                    }
                    onDismissed: Qt.callLater(() => {
                        // The queued drop must not destroy a popup a host reopen made visible again.
                        if (!popupSurface.visible) host.drop(entry.modelData);
                    })
                }
            }

            Component {
                id: layer
                SummonLayer {
                    id: layerSurface
                    pluginId: entry.modelData
                    kind: host.kind
                    request: entry.request
                    onBuilt: instance => {
                        host.rememberFocuser(entry.modelData, () => focusInitial());
                        if (host.built(entry.modelData, instance)) focusInitial();
                    }
                    onDismissed: Qt.callLater(() => host.drop(entry.modelData))

                    Connections {
                        target: host
                        function onDropping(id) { if (id === entry.modelData) layerSurface.unmap(); }
                    }
                }
            }
        }
    }
}
