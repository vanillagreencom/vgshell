import QtQuick
import Quickshell
import Quickshell.Io
import "VpnLogic.js" as Logic

// One open picker's discovery and one serialized location change. The
// service retains the shared profile lock, state writer and status reader.
Item {
    id: root
    required property var controller
    property string opened: ""
    property var catalog: ({ kind: "closed" })
    property var value: ({ phase: "closed", problem: "", suggestion: null, suggestionProblem: "", targetRefused: false })
    property var operation: null
    property var target: null
    readonly property bool changing: operation !== null
    property string step: ""
    readonly property bool wantsStatus: step === "protection" || step === "allowance"
    property bool canceled: false
    property var scope: null
    property var pendingScope: null
    property var suggestion: null
    property string suggestionProblem: ""

    function publish(phase, problem) {
        value = { phase: phase, problem: problem || "", suggestion, suggestionProblem, targetRefused: opened !== "" && target === null };
        return controller.report("nordState", value);
    }
    function refuseTarget() {
        target = null;
        pendingScope = null;
        scope = null;
        suggestion = null;
        suggestionProblem = "";
        if (step === "suggestion" && worker.running) worker.signal(9);
        const problem = Logic.nordProblem("target");
        if (changing) finish(problem);
        else publish("failed", problem);
    }
    function request(request) {
        if (request.kind === "profile") {
            if (changing) return "busy";
            const uuid = request.uuid === Logic.NORD_NONE ? "" : request.uuid;
            if (uuid !== "" && uuid !== Logic.NORD_AUTOMATIC
                && !controller.profiles.rows.some(row => row.uuid === uuid && row.type === "wireguard")) return "refused: nord=profile";
            return controller.shell.configure.set("nordProfile", uuid);
        }
        if (request.kind === "close") {
            if (request.id !== opened) return "ok";
            opened = "";
            target = null;
            catalog = { kind: "closed" };
            controller.report("nordCountries", []);
            pendingScope = null;
            scope = null;
            suggestion = null;
            suggestionProblem = "";
            // Discovery and recommendation may be canceled. Once the write
            // starts the operation must settle its acknowledgement/reconnect.
            if (["catalog", "suggestion", "protection", "recommendation", "profile-list", "profile-details", "peer"].indexOf(step) !== -1) {
                canceled = true;
                if (worker.running) worker.signal(9);
            }
            publish(changing ? "changing" : "closed", value.problem);
            return "ok";
        }
        if (request.kind === "open") {
            if (changing || worker.running) return "busy";
            if (typeof request.id !== "string" || request.id === "") return "refused: nord=id";
            if (opened === request.id) return "ok";
            if (opened !== "") return "busy";
            if (controller.shell.requirements.missing.indexOf("curl") !== -1) return "refused: nord=curl";
            const saved = controller.shell.settings.nordProfile;
            if (controller.nordProfile.uuid === "") return "refused: nord=profile";
            target = { uuid: controller.nordProfile.uuid, saved };
            opened = request.id;
            canceled = false;
            catalog = { kind: "loading" };
            publish("loading", "");
            run("catalog", Logic.nordFetchArgv());
            return "ok";
        }
        if (request.kind === "suggest") {
            if (request.id !== opened || opened === "" || target === null || catalog.kind !== "ready" || changing) return "refused: nord=state";
            const country = catalog.rows.find(row => row.id === request.countryId);
            if (!country || (request.regionId !== 0 && !country.subdivisions.some(row => row.id === request.regionId))) return "refused: nord=scope";
            const next = { countryId: country.id, regionId: request.regionId };
            if (scope !== null) {
                pendingScope = next;
                worker.signal(9);
            }
            else suggest(next);
            return "ok";
        }
        if (request.kind !== "city" || opened === "" || target === null || catalog.kind !== "ready") return "refused: nord=state";
        if (changing || controller.changeBusy || (worker.running && step !== "suggestion")) return "busy";
        if (controller.killReady && controller.killFile.kind !== "valid" && controller.killFile.kind !== "missing") return "refused: nord=kill-switch";
        const uuid = target.uuid;
        if (controller.shell.settings.nordProfile !== target.saved || controller.nordProfile.uuid !== uuid) {
            refuseTarget();
            return "ok";
        }
        const row = controller.profiles.rows.find(candidate => candidate.uuid === uuid && candidate.type === "wireguard");
        const country = catalog.rows.find(candidate => candidate.id === request.countryId);
        if (!row || ["", "activated"].indexOf(row.state) === -1 || !country || !country.cities.some(city => city.id === request.cityId
            && (country.subdivisions.length === 0 || city.subdivision_id === request.subdivisionId))) return "refused: nord=profile";
        if (controller.shell.requirements.missing.indexOf("curl") !== -1) return "refused: nord=curl";
        operation = { uuid: uuid, saved: target.saved, name: row.name, type: row.type, state: row.state, cityId: request.cityId,
            armed: false, server: null, fresh: null, plan: null };
        controller.profileAction = { kind: "nord", uuid: row.uuid, name: row.name };
        controller.profileProblem = null;
        canceled = false;
        pendingScope = null;
        suggestion = null;
        suggestionProblem = "";
        if (!publish("changing", "")) { finish(Logic.nordProblem("catalog")); return "ok"; }
        if (step === "suggestion") worker.signal(9);
        else beginChange();
        return "ok";
    }
    function beginChange() {
        // Setup can need repair while an installed helper still holds the
        // table (checkKillPlan). Observe that protection before any write;
        // killReady alone cannot rule it out.
        if (Logic.checkKillPlan(controller.killStep) === "none") run("recommendation", Logic.nordFetchArgv(operation.cityId));
        else {
            step = "protection";
            allowanceDeadline.restart();
            controller.readKillStatus();
        }
    }
    function suggest(next) {
        scope = next;
        suggestion = null;
        suggestionProblem = "";
        publish("ready", "");
        run("suggestion", Logic.nordFetchArgv(undefined, next));
    }
    function run(next, argv) {
        step = next;
        worker.command = argv;
        worker.environment = next === "catalog" || next === "recommendation" || next === "suggestion"
            ? { PATH: Quickshell.env("PATH"), LC_ALL: "C" } : controller.nmcliEnvironment;
        worker.completion = null;
        worker.running = true;
        deadline.restart();
    }
    function finish(problem) {
        retry.stop();
        allowanceDeadline.stop();
        const wasChanging = changing;
        operation = null;
        step = "";
        scope = null;
        publish(opened === "" ? "closed" : problem === "" ? "done" : "failed", problem);
        if (wasChanging) {
            controller.profileAction = null;
            controller.refresh("");
        }
    }
    function ended(code, text) {
        deadline.stop();
        if (canceled) { canceled = false; finish(""); return; }
        if (step === "catalog") {
            catalog = Logic.nordCatalog(code, text);
            // Refuse the catalog rather than silently publishing a partial list.
            if (catalog.kind === "ready" && !controller.report("nordCountries", catalog.rows)) catalog = { kind: "refused" };
            step = "";
            publish(catalog.kind === "ready" ? "ready" : "failed", catalog.kind === "ready" ? "" : Logic.nordProblem("catalog"));
            return;
        }
        if (step === "suggestion") {
            // A refused target stays refused even if its canceled lookup
            // produces a complete answer before the signal reaches it.
            if (target === null) { step = ""; return; }
            if (changing) {
                scope = null;
                beginChange();
            } else if (pendingScope !== null) {
                const next = pendingScope;
                pendingScope = null;
                suggest(next);
            } else {
                const city = Logic.nordSuggestedCity(code, text, catalog, scope);
                suggestion = city.kind === "ready" ? Object.assign({ requestedRegion: scope.regionId }, city) : null;
                suggestionProblem = Logic.nordLookupProblem(city, "city recommendations");
                scope = null;
                step = "";
                publish("ready", "");
            }
            return;
        }
        if (step === "recommendation") {
            const server = Logic.nordServer(code, text);
            if (server.kind !== "ready") { finish(Logic.nordProblem("recommendation")); return; }
            operation = Object.assign({}, operation, { server: server });
            if (operation.saved === Logic.NORD_AUTOMATIC) run("profile-list", Logic.PROFILE_LIST_ARGV);
            else run("peer", Logic.nordPeerArgv(operation.uuid));
        } else if (step === "profile-list") {
            const listing = Logic.list(code, text);
            const key = Logic.detailsKey(listing);
            if (listing.state !== "available" || key === "" || listing.count !== listing.rows.length) {
                refuseTarget();
                return;
            }
            operation = Object.assign({}, operation, { fresh: { listing, key } });
            run("profile-details", Logic.detailsArgv(key));
        } else if (step === "profile-details") {
            const details = Logic.details(code, text, operation.fresh.key);
            if (details === null) { refuseTarget(); return; }
            operation = Object.assign({}, operation, { fresh: { listing: operation.fresh.listing, details } });
            run("peer", Logic.nordPeerArgv(operation.uuid));
        } else if (step === "peer") {
            if (code !== 0) { finish(Logic.nordProblem("peer")); return; }
            if (operation.armed && (!controller.killReady || controller.killFile.kind !== "valid" || controller.killFile.mode === "off"
                || controller.killFile.meantOn.toLowerCase() !== operation.uuid)) { finish(Logic.nordProblem("protection")); return; }
            const plan = Logic.nordWritePlan(operation, controller.shell.settings.nordProfile, operation.fresh, text, operation.server,
                controller.killReady && controller.killFile.kind === "valid" && controller.killFile.mode !== "off"
                && controller.killFile.meantOn.toLowerCase() === operation.uuid, controller.nordInventory);
            if (plan.kind !== "ready") {
                if (plan.reason === "target") refuseTarget();
                else finish(Logic.nordProblem("peer"));
                return;
            }
            operation = Object.assign({}, operation, { plan: plan, endpoint: /(?:^| )endpoint=([^ ]+)/.exec(plan.argv[6])[1] });
            run("modify", plan.argv);
        } else if (code !== 0) finish(Logic.nordProblem(step));
        else if (step === "modify") {
            if (operation.plan.refreshAllowance) {
                step = "allowance";
                const reply = controller.writeState(file => file.kind === "valid" && file.mode !== "off" && file.meantOn.toLowerCase() === operation.uuid ? {} : null,
                    ok => {
                        if (!ok || controller.killFile.kind !== "valid" || controller.killFile.mode === "off" || controller.killFile.meantOn.toLowerCase() !== operation.uuid) finish(Logic.nordProblem("allowance"));
                        else { allowanceDeadline.restart(); controller.readKillStatus(); }
                    }, true);
                if (reply !== "ok") finish(Logic.nordProblem("allowance"));
            } else reconnect();
        } else if (step === "down") run("up", ["nmcli", "connection", "up", "uuid", operation.uuid]);
        else if (step === "up") {
            const uuid = operation.uuid;
            finish("");
            controller.startCheck(uuid, true);
        }
    }
    function reconnect() {
        allowanceDeadline.stop();
        retry.stop();
        if (operation.plan.reconnect) run("down", ["nmcli", "connection", "down", "uuid", operation.uuid]);
        else finish("");
    }
    function statusRead(status) {
        if (step === "protection") {
            if (canceled) { canceled = false; finish(""); return; }
            if (status !== null && status.state === "unavailable" && status.profile === "" && status.reason === "cache-unreadable") { retry.restart(); return; }
            const armed = status !== null && (status.state === "holding" || status.state === "passing") && status.profile === operation.uuid;
            if (status !== null && status.state !== "off" && !(armed && controller.killReady && controller.killFile.kind === "valid"
                && controller.killFile.mode !== "off" && controller.killFile.meantOn.toLowerCase() === operation.uuid)) {
                finish(Logic.nordProblem("protection"));
                return;
            }
            allowanceDeadline.stop();
            retry.stop();
            operation = Object.assign({}, operation, { armed: armed });
            run("recommendation", Logic.nordFetchArgv(operation.cityId));
            return;
        }
        if (step !== "allowance" || controller.stateWrite !== null) return;
        const outcome = Logic.nordRefreshOutcome(status, { uuid: operation.uuid, endpoint: operation.endpoint });
        if (outcome === "armed") reconnect();
        else if (outcome === "failed") finish(Logic.nordProblem("allowance"));
        else retry.restart();
    }
    Timer { id: retry; interval: Logic.ARM_RETRY_MS; onTriggered: root.controller.readKillStatus() }
    Timer { id: allowanceDeadline; interval: Logic.ARM_WAIT_MS; onTriggered: root.finish(root.canceled ? "" : Logic.nordProblem(root.step)) }
    Timer { id: deadline; interval: Logic.ACTION_MS; onTriggered: worker.signal(9) }
    // Process owns the child on destruction; signal(9) bounds cancellation.
    // RunningChanged permits the next launch, and collectors finish first:
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/StdioCollector/
    Process {
        id: worker
        property var completion: null
        clearEnvironment: true
        stdout: StdioCollector { id: output; waitForEnd: true }
        stderr: StdioCollector { waitForEnd: true }
        onExited: (code, status) => { worker.completion = { code: code, status: status }; }
        onRunningChanged: if (!running) root.ended(root.controller.codeOf(completion), output.text)
    }
}
