import QtQuick
import QtTest
import Quickshell.Io
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.tailscale" as Tailscale
import "../../shell/plugins/vgs.tailscale/TailscaleLogic.js" as Logic

// The Tailscale flyout by keyboard alone, over a stub shell whose status
// values the plugin's own logic makes from one tailnet: this device, a
// tagged online gateway and an offline attic-nas that offer themselves as
// exit nodes, a phone, and Mullvad's Stockholm (in use, and suggested) and
// Gothenburg in Sweden and Zurich in Switzerland. The stub answers each
// action as the service's command judge does and records the ones it
// takes. The flyout opens on its header switch and draws no poll
// setting; Tab reaches Add account, Sign out and the selected account;
// a fresh Checking status keeps body focus when access becomes ready,
// and the card keeps the same one-stop account list; signed out, the
// card's sentence names a control that acts: Sign in over a read list,
// else the offered setup step, else Add account;
// Sign out asks first, and only the dialog's accept sends `logout`; the
// copy icon puts this device's address, and a network device's, on the
// clipboard and reads Copied while it confirms; Connect in terminal shows
// on the devices that run an ssh server and hands the core the device's
// name and DNS name, a launcher with no terminal leaves the launcher-missing
// line, and a missing ssh raises its requirement notice instead; a star
// leads each network device's icons, and over the production service its
// click writes the starred node IDs and lists that device first, star
// checked, until the row's menu clears it; the Exit node row opens the
// chooser on its search field and asks for a suggestion, at its top, and
// Back or Escape leaves each view with the keyboard on the row it came
// from; the card keeps its height while the chooser shows; Tailscale
// stopping leaves the chooser with the keyboard on the header switch; an
// offline node of your own is refused with its sentence and nothing runs.
// Down from the search field lands on Recommended when the suggestion is
// read after the chooser opened.
// The System pane uses the shared account and device lists in open
// sections. It keeps Account and This device while approval waits, and
// expands exit countries inline: Tab enters the cities, Shift+Tab returns
// to their Disclosure, and Clear search returns to the field. Stopping
// returns the chooser's keyboard to the connection switch.
// While Tailscale runs, "Connected to this device" sits between this
// device and the network devices, a Tab stop, and in the pane between
// This device and Exit node: each device connected in is a row that takes
// no click, a failed read and userspace networking say so, the latter
// with its info mark, and a missing `ss` offers its requirement; with no
// reading it draws nothing.
// inputs: shell/plugins/vgs.tailscale/* shell/Ui/* shell/Ui/**/* shell/Commons/*
Item {
    id: root
    width: 600
    height: 1000

    // Each request the flyout makes of the stub shell, in order: IPC calls
    // as [name, arg], actions the judge took as [kind, id].
    property var calls: []
    property var actions: []

    readonly property string mullvadTag: "tag:mullvad-exit-node"
    // The daemon's state, which a case changes and cleanup() restores.
    property string backend: "Running"
    // Whether the service has read its suggestion, which a case clears
    // and cleanup() restores.
    property bool suggested: true
    property bool checkingSetup: false
    // Whether the service read the accounts list, which a case clears and
    // cleanup() restores.
    property bool accountsRead: true
    // Whether the status read names the account, which a case clears and
    // cleanup() restores: NeedsLogin status carries no User entry.
    property bool statusAccount: true
    // Whether the core offers the Allow step, which a case sets and
    // cleanup() restores; the operator is then not yet this login.
    property bool allowOffered: false
    // The stub's ssh: whether the requirement scan misses it, the answer
    // its `shell.tui.ssh` gives, each call as [name, host] and the last
    // call's `done`; and each requirement offer's commands.
    property bool sshMissing: false
    property bool tailscaleMissing: false
    property string sshAnswer: "ok"
    property var sshCalls: []
    property var sshDone: null
    property var offers: []
    // The `inbound` value the service publishes, undefined before its
    // first, which a case sets and cleanup() restores.
    property var inbound: undefined
    readonly property var snapshot: Logic.snapshot(0, JSON.stringify({
        BackendState: root.backend,
        Self: { ID: "nDESK", HostName: "desk", DNSName: "desk.tail-fixture.ts.net.", OS: "linux", UserID: 1, TailscaleIPs: ["100.64.0.1"] },
        CurrentTailnet: { Name: "example.com" },
        User: root.statusAccount ? { "1": { LoginName: "amelie@example.com" } } : {},
        Peer: {
            a: { ID: "nGATE", HostName: "gateway", DNSName: "gateway.tail-fixture.ts.net.", OS: "linux", Tags: ["tag:server"], TailscaleIPs: ["100.64.0.2"], Online: true, ExitNodeOption: true },
            b: { ID: "nATTIC", HostName: "attic-nas", DNSName: "attic-nas.tail-fixture.ts.net.", OS: "linux", TailscaleIPs: ["100.64.0.3"], Online: false, ExitNodeOption: true },
            c: { ID: "nPIXEL", HostName: "pixel", DNSName: "pixel.tail-fixture.ts.net.", OS: "android", TailscaleIPs: ["100.64.0.4"], Online: true },
            d: { ID: "mSTO", DNSName: "se-sto-wg-001.mullvad.ts.net.", Tags: [mullvadTag], TailscaleIPs: ["100.64.2.1"], Online: true, ExitNodeOption: true, ExitNode: true,
                Location: { Country: "Sweden", CountryCode: "SE", City: "Stockholm", CityCode: "STO", Priority: 100 } },
            e: { ID: "mGOT", DNSName: "se-got-wg-001.mullvad.ts.net.", Tags: [mullvadTag], TailscaleIPs: ["100.64.2.2"], Online: true, ExitNodeOption: true,
                Location: { Country: "Sweden", CountryCode: "SE", City: "Gothenburg", CityCode: "GOT", Priority: 50 } },
            f: { ID: "mZRH", DNSName: "ch-zrh-wg-001.mullvad.ts.net.", Tags: [mullvadTag], TailscaleIPs: ["100.64.2.3"], Online: true, ExitNodeOption: true,
                Location: { Country: "Switzerland", CountryCode: "CH", City: "Zurich", CityCode: "ZRH", Priority: 80 } }
        }
    }), "")
    readonly property var accounts: [
        { id: "a1", tailnet: "example.com", account: "amelie@example.com", current: true },
        { id: "a2", tailnet: "example.org", account: "amelie@example.org", current: false }
    ]
    readonly property var setupLine: Logic.setup({ missing: false, state: "running", service: "ready", operator: allowOffered ? "needed" : "ready" })

    function values() {
        return {
            tailscale: Logic.published(root.tailscaleMissing, snapshot, checkingSetup ? null : setupLine, { accounts: root.accountsRead ? accounts : [], accountsRead: root.accountsRead, action: "", login: "idle", problem: "",
                suggestion: root.suggested ? Logic.suggestion("se-sto-wg-001.mullvad.ts.net", snapshot) : null }),
            devices: Logic.devices(snapshot.peerRows, []),
            exitNodes: snapshot.exitNodes,
            inbound: root.inbound
        };
    }

    function call(name, arg) {
        root.calls = root.calls.concat([[name, arg]]);
        if (name !== "action") return "ok";
        const request = JSON.parse(arg);
        const plan = Logic.command(request, { state: snapshot.state, targets: snapshot.targets, accounts: accounts });
        if (plan.refusal !== undefined) return plan.refusal;
        root.actions = root.actions.concat([[request.kind, request.id]]);
        return "ok";
    }

    QtObject {
        id: stub
        readonly property var settings: ({ pollSeconds: 30 })
        readonly property var configure: ({ set: (key, value) => root.call(key, value) })
        readonly property var status: ({ values: root.values(), act: key => "ok",
            rows: root.allowOffered ? [{ key: "setup", hint: root.setupLine.hint, action: { offered: true, label: "Allow" } }] : [] })
        readonly property var ipc: ({ call: (name, arg) => root.call(name, arg) })
        readonly property var surfaces: ({ summon: () => "ok", hide: () => "ok", toggle: () => root.call("toggle", "") })
        readonly property var requirements: ({ missing: root.sshMissing ? ["ssh"] : [], offer: commands => { root.offers = root.offers.concat([commands]); return "ok"; } })
        readonly property var tui: ({ ssh: (name, host, done) => { root.sshCalls = root.sshCalls.concat([[name, host]]); root.sshDone = done; return root.sshAnswer; } })
    }

    Tailscale.Panel { id: panel; width: implicitWidth; height: 900 }
    Tailscale.Widget { id: widget; x: 550; shell: stub; width: implicitWidth; height: implicitHeight }
    Component {
        id: freshPanel
        Tailscale.Panel { width: implicitWidth; height: 900; z: 1; shell: stub }
    }
    // Only the surface host and core capabilities are stand-ins here.
    // Widget clicks enter the real panel/body lease and production service;
    // Process.finish supplies the engine's exited-before-runningChanged order.
    Component {
        id: pollingFlyout
        Item {
            id: world
            width: 600
            height: 1000
            z: 2
            property alias service: pollingService
            property alias panel: pollingPanelLoader.item
            property alias panelLoader: pollingPanelLoader
            property alias widget: pollingWidget
            property var handlers: ({})
            property var writes: ({})
            property var setupDone: []
            property bool opened: false
            property bool closing: false
            property string toggleReply: "ok"
            // Each setting the views wrote through `configure`, as [key, value].
            property var configured: []
            property string statusText: JSON.stringify({ BackendState: "Running", TUN: true,
                Self: { ID: "self", HostName: "desk", TailscaleIPs: ["100.64.0.1"] } })
            // SummonHost.toggle -> SummonPopup.requestDismiss keeps the body
            // until finishDismiss. A toggle while closing reopens that same
            // body before closeInstance, rather than releasing its lease.
            function finishDismiss() {
                panel.close();
                panel.visible = false;
                opened = false;
                closing = false;
            }
            QtObject {
                id: pollingShell
                property var settings: ({ pollSeconds: 30, hideConnectTags: "", starred: [] })
                readonly property var handoff: ({ offer: () => () => {} })
                readonly property var configure: ({ set: (key, value) => {
                    world.configured = world.configured.concat([[key, value]]);
                    pollingShell.settings = Object.assign({}, pollingShell.settings, { [key]: value });
                    return "ok";
                } })
                readonly property var requirements: ({ missing: [], outdated: [], revision: 0 })
                readonly property var system: ({
                    state: { "service-tailscaled": { state: "ready" }, "tailscale-operator": { state: "ready" } },
                    refresh: done => { world.setupDone = world.setupDone.concat([done]); return "ok"; }
                })
                readonly property var status: ({ values: world.writes, rows: [], isOk: reply => reply === "ok",
                    set: (key, value) => { world.writes = Object.assign({}, world.writes, { [key]: value }); return "ok"; } })
                readonly property var ipc: ({
                    handle: (name, handler) => { world.handlers = Object.assign({}, world.handlers, { [name]: handler }); return "ok"; },
                    call: (name, arg) => world.handlers[name](arg)
                })
                readonly property var surfaces: ({
                    toggle: (kind, payload, anchor) => {
                        if (world.toggleReply !== "ok") return world.toggleReply;
                        if (world.opened && !world.closing) world.closing = true;
                        else {
                            world.closing = false;
                            world.panel.open(payload);
                            world.opened = true;
                            world.panel.visible = true;
                        }
                        return "ok";
                    }
                })
            }
            Loader {
                id: pollingPanelLoader
                sourceComponent: Tailscale.Panel { width: implicitWidth; height: 900; shell: pollingShell; visible: false }
            }
            Tailscale.Widget { id: pollingWidget; x: 550; shell: pollingShell; width: implicitWidth; height: implicitHeight }
            Tailscale.Service { id: pollingService; shell: pollingShell }
            Component.onDestruction: if (panel !== null) panel.close()
        }
    }
    // The System pane's body, made by the cases that read it, over the
    // flyout, which they hide.
    Component {
        id: paneBody
        Tailscale.TailscaleBody { width: 560; z: 1; shell: stub; expanded: true }
    }
    // A chooser alone, with its own search field.
    Component {
        id: chooserAlone
        Item {
            readonly property alias chooser: alone
            readonly property alias field: aloneField
            width: 480
            height: 900
            z: 1
            TextField { id: aloneField; width: 480 }
            Tailscale.ExitNodes {
                id: alone
                y: 60
                width: 480
                tailscale: Logic.unread()
                searchField: aloneField
            }
        }
    }
    Component { id: chooseSpy; SignalSpy { signalName: "chose" } }
    // Reads the clipboard back.
    TextEdit { id: paste; y: 950; width: 300; height: 20 }

    UnitCase {
        name: "tailscale_flyout"
        when: windowShown

        function init() {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            panel.shell = stub;
            panel.open("{}");
            renderedFrame(panel);
            root.calls = [];
            root.actions = [];
            const start = panel.initialFocus;
            start.forceActiveFocus(Qt.OtherFocusReason);
        }

        function cleanup() {
            panel.close();
            panel.height = 900;
            panel.visible = true;
            root.backend = "Running";
            root.suggested = true;
            root.checkingSetup = false;
            root.accountsRead = true;
            root.statusAccount = true;
            root.allowOffered = false;
            root.sshMissing = false;
            root.tailscaleMissing = false;
            root.sshAnswer = "ok";
            root.sshCalls = [];
            root.sshDone = null;
            root.offers = [];
            root.inbound = undefined;
        }

        function find(item, wanted) {
            for (const child of item.children) {
                if (child.visible && wanted(child)) return child;
                const found = find(child, wanted);
                if (found !== null) return found;
            }
            return null;
        }
        function named(name) {
            const found = find(panel, item => item.objectName === name);
            verify(found !== null, "the flyout shows " + name);
            return found;
        }
        function focused() { return root.Window.window.activeFocusItem; }
        function within(item, ancestor) {
            for (let at = item; at !== null; at = at.parent) if (at === ancestor) return true;
            return false;
        }
        function tabTo(test, what) {
            for (let presses = 0; !test(focused()); presses++) {
                verify(presses < 30, "Tab reaches " + what);
                keyClick(Qt.Key_Tab);
            }
        }

        function test_opens_on_the_switch_with_no_poll_setting() {
            compare(panel.initialFocus.Accessible.name, "Tailscale", "the header switch takes the keys");
            compare(find(panel, item => item.objectName === "tailscale-poll"), null, "the flyout draws no Delay");
        }
        function reading(verb) {
            const found = ProcessRegistry.processes.filter(row => row.running &&
                (verb === "ss" ? row.command[0] === "ss" : row.command[1] === verb));
            compare(found.length, 1, "one " + verb + " read");
            return found[0];
        }
        function finishCycle(world) {
            reading("status").finish(0, 0, world.statusText, "");
            reading("ss").finish(0, 0, "", "");
            reading("switch").finish(0, 0, "[]", "");
            world.setupDone[world.setupDone.length - 1]();
        }
        function freshPollingFlyout() {
            panel.visible = false;
            const made = createTemporaryObject(pollingFlyout, root);
            verify(made !== null);
            finishCycle(made);
            reading("exit-node").finish(0, 0, "{}", "");
            compare(made.service.checkingSetup, false);
            renderedFrame(made.widget);
            return made;
        }
        function clickPollingWidget(world) {
            const button = find(world.widget, item => item.countLevel !== undefined);
            verify(button !== null);
            mouseClick(button);
        }
        function test_open_events_and_lease_end_each_request_one_fresh_cycle_data() {
            const rows = [];
            for (const route of ["widget open", "close", "reopen", "direct open", "destroy", "refused", "coalesced gestures"])
                for (const held of ["idle", "status", "socket"])
                    rows.push({ tag: route + "/" + held, route: route, held: held });
            return rows;
        }
        // expected-log: tailscale widget: panel refused: restart=owed -- Plugins.route refuses an uncompiled panel after core changes
        function test_open_events_and_lease_end_each_request_one_fresh_cycle(data) {
            const made = freshPollingFlyout();
            const retained = ["close", "reopen", "direct open", "destroy"].indexOf(data.route) !== -1;
            if (retained) {
                clickPollingWidget(made);
                finishCycle(made);
            }
            if (data.held !== "idle") {
                made.service.refresh();
                if (data.held === "socket") reading("status").finish(0, 0, made.statusText, "");
            }
            const before = made.service.pollsStarted;
            switch (data.route) {
            case "close":
            case "reopen":
                clickPollingWidget(made);
                compare(made.closing, true);
                compare(made.service.leaseCount, 1, "close motion retains the body lease");
                compare(made.service.pollsStarted, before, "the host has not delivered close yet");
                if (data.route === "close") made.finishDismiss();
                else clickPollingWidget(made);
                break;
            case "direct open": made.panel.open("{}"); break;
            case "destroy":
                made.panelLoader.active = false;
                tryCompare(made.service, "leaseCount", 0);
                break;
            case "refused":
                made.toggleReply = "refused: restart=owed";
                clickPollingWidget(made);
                break;
            case "coalesced gestures":
                clickPollingWidget(made);
                clickPollingWidget(made);
                clickPollingWidget(made);
                break;
            case "widget open": clickPollingWidget(made); break;
            default: fail("unknown route " + data.route);
            }
            const open = ["widget open", "reopen", "direct open", "coalesced gestures"].indexOf(data.route) !== -1;
            compare(made.service.leaseCount, open ? 1 : 0);
            compare(made.service.pollInterval, open ? 3000 : 30000);
            const queued = data.held !== "idle" || data.route === "coalesced gestures";
            compare(made.service.pollsStarted, before + (data.held === "idle" ? 1 : 0), "no parallel or duplicate opening poll");
            compare(made.service.poll.again, queued);
            verify(made.service.checkingSetup);
            if (open) verify(find(made.panel, item => item.lockReason !== undefined).lockReason !== "");
            if (queued) {
                if (data.held !== "socket") reading("status").finish(0, 0, made.statusText, "");
                reading("ss").finish(0, 0, "", "");
                reading("switch").finish(0, 0, "[]", "");
                made.setupDone[made.setupDone.length - 1]();
                verify(made.service.checkingSetup, "a pre-request completion cannot unlock Checking");
                compare(made.service.pollsStarted, before + (data.held === "idle" ? 2 : 1));
            }
            finishCycle(made);
            compare(made.service.checkingSetup, false, "one post-request completion unlocks Checking");
            compare(made.service.poll.flight, false, "no redundant status/socket round");
            compare(ProcessRegistry.runningWithVerb("switch").length, 0, "no redundant accounts round");
            if (open) compare(find(made.panel, item => item.lockReason !== undefined).lockReason, "");
            if (made.panel !== null) made.panel.close();
        }

        function test_accounts_card_has_header_actions_and_a_keyboard_list_data() {
            return [
                { tag: "fresh ready", checking: false },
                { tag: "fresh checking then ready", checking: true }
            ];
        }
        function test_accounts_card_has_header_actions_and_a_keyboard_list(data) {
            panel.visible = false;
            root.checkingSetup = data.checking;
            const made = createTemporaryObject(freshPanel, root);
            made.open("{}");
            renderedFrame(made);
            verify(root.calls.some(entry => entry[0] === "lease" && JSON.parse(entry[1]).open), "the fresh view opens its service lease");
            const card = findIn(made, "tailscale-accounts-card");
            const accounts = findIn(made, "tailscale-accounts");
            compare(accounts.rows.map(row => row.key), ["a1", "a2"]);
            compare(accounts.current, 0, "the fresh list starts on the first account");
            compare(accounts.selectedKey, "a1");
            compare(accounts.chosenByUser, false);
            const initial = made.initialFocus;
            initial.forceActiveFocus(Qt.OtherFocusReason);
            const trace = [];
            function snapshot(stage) {
                trace.push({ stage: stage, current: accounts.current, selectedKey: accounts.selectedKey,
                    focusText: focused() === null ? null : focused().text,
                    focusName: focused() === null ? null : focused().Accessible.name,
                    listActiveFocus: accounts.activeFocus,
                    rows: [0, 1].map(index => ({ key: accounts.rowAt(index).key,
                        activeFocusOnTab: accounts.rowAt(index).activeFocusOnTab,
                        focusPolicy: accounts.rowAt(index).focusPolicy,
                        activeFocus: accounts.rowAt(index).activeFocus })) });
            }
            snapshot("opened");
            compare(accounts.lock.locked, data.checking);
            if (data.checking) {
                verify(initial.lockReason !== undefined, "Checking opens on the body");
                root.checkingSetup = false;
                tryCompare(accounts.lock, "locked", false);
                snapshot("access-ready");
                compare(focused(), initial, "access becoming ready keeps body focus");
            }
            verify(card.visible);
            compare(findIn(made, "tailscale-accounts-header").text, "Accounts");
            const add = findIn(made, "tailscale-add-account");
            const signOut = findIn(made, "tailscale-sign-out");
            compare(add.label, "Add account");
            compare(signOut.label, "Sign out");
            verify(add.y + add.height < accounts.y);
            add.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(root.actions, [["add-account", ""]]);
            keyClick(Qt.Key_Tab);
            compare(focused(), signOut);
            snapshot("before-account-entry");
            const beforeCurrent = accounts.current;
            const beforeKey = accounts.selectedKey;
            keyClick(Qt.Key_Tab);
            const entered = focused();
            snapshot("entered");
            keyClick(Qt.Key_Tab);
            const next = focused();
            snapshot("one-tab-after-entry");
            console.info("tailscale-account-tab-trace " + JSON.stringify({ tag: data.tag, states: trace }));
            compare(beforeCurrent, 0, "the fresh checking transition keeps the selected position");
            compare(beforeKey, "a1", "the fresh checking transition keeps the selected account");
            compare(entered, accounts.rowAt(0), "Tab enters amelie@example.com exactly");
            compare(entered.text, "amelie@example.com");
            compare(next, findIn(made, "tailscale-this-device"), "one Tab leaves the accounts for This device");
            made.close();
        }

        function test_signed_out_saved_account_sign_in_targets_its_id() {
            root.backend = "NeedsLogin";
            // A Column places its children at polish, so the geometry below
            // reads the card only after a frame.
            renderedFrame(panel);
            const list = named("tailscale-accounts");
            compare(list.actionOf(list.rows[1]).text, "Sign in");
            // The why stands once, inside the card before the rows it explains.
            const hint = named("tailscale-signed-out-hint");
            verify(within(hint, named("tailscale-accounts-card")));
            verify(hint.y + hint.height <= list.y, "the hint stands before the rows");
            compare(find(panel, item => item.objectName === "tailscale-state-hint"), null, "the hint draws once");
            list.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(root.actions, [["sign-in", "a2"]]);
        }

        // An accounts read that failed still names the signed-in account
        // and its tailnet, as the status read gives them, and sends nothing
        // for that row; signed out, it offers no first sign-in, since saved
        // accounts may exist.
        function test_failed_accounts_read_draws_the_status_account() {
            root.accountsRead = false;
            const list = named("tailscale-accounts");
            compare(list.rows.map(row => [row.text, row.secondary]), [["amelie@example.com", "example.com"]]);
            compare(list.rowAt(0).text, "amelie@example.com");
            verify(list.rowAt(0).visible, "the account row is drawn");
            compare(list.actionOf(list.rows[0]), null);
            list.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(root.actions, [], "the status row sends no request");
            root.backend = "NeedsLogin";
            compare(find(panel, item => item.objectName === "tailscale-sign-in"), null, "no first sign-in over an unread list");
        }

        // Signed out, the card's sentence names a control the card or the
        // setup step offers now: over an unread list with no status
        // account the view draws no Sign in, so the sentence must name
        // another control that can act.
        function test_signed_out_hint_names_a_control_that_acts_data() {
            return [
                { tag: "read list", read: true, account: true, allow: false, control: "sign-in" },
                { tag: "unread list, Allow offered", read: false, account: false, allow: true, control: "setup" },
                { tag: "unread list, no step", read: false, account: false, allow: false, control: "add-account" }
            ];
        }
        function test_signed_out_hint_names_a_control_that_acts(data) {
            root.accountsRead = data.read;
            root.statusAccount = data.account;
            root.allowOffered = data.allow;
            root.backend = "NeedsLogin";
            renderedFrame(panel);
            verify(named("tailscale-signed-out-hint").text !== "", "the card says what to do");
            const body = find(panel, item => item.stateHint !== undefined && item.signInReason !== undefined);
            const control = body.stateHint.control;
            compare(control, data.control);
            if (control === "setup") {
                const step = named("tailscale-setup");
                verify(step.enabled, "the setup step acts");
            } else if (control === "add-account") {
                compare(named("tailscale-add-account").disabledReason, "", "Add account acts");
            } else {
                verify(control === "sign-in", "the hint names a known control: " + control);
                const first = find(panel, item => item.objectName === "tailscale-sign-in");
                const list = find(panel, item => item.objectName === "tailscale-accounts");
                const rowAction = list !== null && list.rows.some(row => list.actionOf(row) !== null);
                verify(first !== null || rowAction, "a Sign in is drawn");
            }
        }

        function test_sign_out_asks_and_only_its_accept_signs_out() {
            const signOut = named("tailscale-sign-out");
            signOut.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const prompt = named("tailscale-sign-out-prompt");
            const cancel = prompt.buttons()[prompt.entries.findIndex(entry => entry.role === "cancel")];
            tryCompare(root.Window.window, "activeFocusItem", cancel);
            keyClick(Qt.Key_Return);
            verify(!prompt.visible, "Cancel closes the confirmation");
            compare(root.actions, [], "Cancel sends nothing");
            compare(focused(), signOut, "the keys return to Sign out");
            keyClick(Qt.Key_Return);
            tryCompare(root.Window.window, "activeFocusItem", cancel);
            keyClick(Qt.Key_Escape);
            verify(!prompt.visible, "Escape closes the confirmation");
            compare(root.actions, [], "Escape sends nothing");
            keyClick(Qt.Key_Return);
            tryCompare(root.Window.window, "activeFocusItem", cancel);
            keyClick(Qt.Key_Tab);
            compare(focused(), prompt.buttons()[prompt.acceptIndex], "Tab moves to the dialog's Sign out");
            keyClick(Qt.Key_Return);
            compare(root.actions, [["logout", ""]]);
            verify(!prompt.visible);
        }

        function test_copy_puts_this_devices_address_on_the_clipboard_data() {
            return [{ tag: "the row", icon: false }, { tag: "the copy icon", icon: true }];
        }
        function test_copy_puts_this_devices_address_on_the_clipboard(data) {
            const row = named("tailscale-this-device");
            const action = named("tailscale-self-copy");
            compare(action.focusPolicy, Qt.NoFocus, "the copy icon is no Tab stop: the row's keys copy");
            const before = [action.iconName, action.label];
            paste.text = "";
            mouseClick(data.icon ? action : row);
            paste.paste();
            compare(paste.text, "100.64.0.1");
            verify(action.iconName !== before[0] && action.label !== before[1], "the icon and its tooltip read the confirmation");
            tryVerify(() => action.iconName === before[0] && action.label === before[1], 5000, "the icon returns once the copy stops confirming");
        }

        // The network devices, open in the flyout: gateway and pixel
        // online, then attic-nas. The list is built once each row draws every
        // icon action and its positioner has placed them in their order: a
        // Row places a new child on a later polish than it sizes it.
        // https://doc.qt.io/qt-6/qml-qtquick-row.html#forceLayout-method
        function builtNetworkList(surface) {
            const read = () => find(surface, item => item.objectName === "tailscale-devices");
            tryVerify(() => {
                const list = read();
                return list !== null && list.rows.length > 0 && list.rows.every(row => {
                    let end = -Infinity;
                    return list.iconActionsOf(row).every(action => {
                        const icon = find(list, item => item.objectName === row.key + "/" + action.key && item.width > 0 && item.height > 0);
                        const placed = icon !== null && icon.mapToItem(list, 0, 0).x >= end;
                        if (placed) end = icon.mapToItem(list, icon.width, 0).x;
                        return placed;
                    });
                });
            }, 5000, "each device row draws its icons in order");
            const list = read();
            renderedFrame(list);
            return list;
        }
        function networkList() {
            named("tailscale-network-devices").expanded = true;
            return builtNetworkList(panel);
        }
        function icon(name) { return find(panel, item => item.objectName === name && item.label !== undefined); }

        function test_network_devices_draw_a_star_connect_where_ssh_runs_and_copy_on_each() {
            const disclosure = named("tailscale-network-devices");
            disclosure.focusItem.forceActiveFocus(Qt.TabFocusReason);
            for (let opening = 0; opening < 2; opening++) {
                keyPress(Qt.Key_Space, Qt.NoModifier, 0);
                verify(disclosure.expanded);
                compare(find(panel, item => item.objectName === "nATTIC/copy"), null, "expansion returns before the last device's controls are built");
                keyRelease(Qt.Key_Space);
                builtNetworkList(panel);
                if (opening === 0) keyClick(Qt.Key_Left);
            }
            const list = named("tailscale-devices");
            const drawn = list.rows.map(row => [row.text, ["star", "connect", "copy"].filter(key => icon(row.key + "/" + key) !== null)]);
            compare(drawn, [["gateway", ["star", "connect", "copy"]], ["pixel", ["star", "copy"]], ["attic-nas", ["star", "connect", "copy"]]]);
            const left = item => item.mapToItem(list, 0, 0).x;
            verify(left(icon("nGATE/connect")) > left(icon("nGATE/star")), "the star sits left of Connect in terminal");
            verify(left(icon("nPIXEL/copy")) > left(icon("nPIXEL/star")), "the star sits left of copy without Connect");
            verify(left(icon("nGATE/copy")) > left(icon("nGATE/connect")), "copy keeps the row's last place");
            compare(left(icon("nPIXEL/copy")), left(icon("nGATE/copy")), "copy keeps one column on every row");
        }

        // The production service and body over one tailnet: a star click
        // writes the starred node IDs through `configure`, and the service,
        // given that setting, lists the device first, its star drawn checked
        // in the shared checked colour; the row's menu, which the keyboard
        // opens, reads Remove from favourites and puts both back.
        function test_a_star_keeps_a_network_device_at_the_top() {
            const made = freshPollingFlyout();
            made.statusText = JSON.stringify({ BackendState: "Running", TUN: true, Self: { ID: "self", HostName: "desk", TailscaleIPs: ["100.64.0.1"] },
                Peer: {
                    a: { ID: "nGATE", HostName: "gateway", DNSName: "gateway.tail-fixture.ts.net.", OS: "linux", TailscaleIPs: ["100.64.0.2"], Online: true },
                    b: { ID: "nATTIC", HostName: "attic-nas", DNSName: "attic-nas.tail-fixture.ts.net.", OS: "linux", TailscaleIPs: ["100.64.0.3"], Online: false },
                    c: { ID: "nPIXEL", HostName: "pixel", DNSName: "pixel.tail-fixture.ts.net.", OS: "android", TailscaleIPs: ["100.64.0.4"], Online: true }
                } });
            clickPollingWidget(made);
            finishCycle(made);
            find(made.panel, item => item.objectName === "tailscale-network-devices").expanded = true;
            const list = builtNetworkList(made.panel);
            const order = () => list.rows.map(row => row.key);
            const star = key => find(made.panel, item => item.objectName === key + "/star" && item.label !== undefined);
            const drawn = key => [star(key).iconName, star(key).label, star(key).checked];
            compare(order(), ["nGATE", "nPIXEL", "nATTIC"]);
            compare(drawn("nATTIC"), ["star", "Add to favourites", false]);
            clickDeviceAction(made.panel, star("nATTIC"));
            compare(made.configured, [["starred", ["nATTIC"]]]);
            compare(order(), ["nATTIC", "nGATE", "nPIXEL"], "the starred device leads");
            compare(drawn("nATTIC"), ["vgs-star-filled", "Remove from favourites", true]);
            compare(drawn("nGATE"), ["star", "Add to favourites", false]);
            tryVerify(() => Qt.colorEqual(star("nATTIC").contentItem.color, Theme.button.checked.foreground), 5000, "the star fills in the checked colour");
            list.current = 0;
            list.focusCurrent(Qt.TabFocusReason);
            tryCompare(list.rowAt(0), "activeFocus", true);
            keyClick(Qt.Key_F10, Qt.ShiftModifier);
            const menu = deepFind(list.rowAt(0), item => item.triggerCurrent !== undefined);
            tryCompare(menu, "opened", true);
            compare(menu.items()[0].text, "Remove from favourites");
            keyClick(Qt.Key_Return);
            compare(made.configured, [["starred", ["nATTIC"]], ["starred", []]]);
            compare(order(), ["nGATE", "nPIXEL", "nATTIC"], "an unstarred device returns to its place");
            compare(drawn("nATTIC"), ["star", "Add to favourites", false]);
            made.panel.close();
        }
        // The first item under ITEM that WANTED takes, drawn or not.
        function deepFind(item, wanted) {
            for (const child of item.children) {
                if (wanted(child)) return child;
                const found = deepFind(child, wanted);
                if (found !== null) return found;
            }
            return null;
        }

        function clickDeviceAction(surface, action) {
            const area = find(surface, item => item.scrollArea !== undefined).scrollArea;
            area.reveal(action);
            verify(renderedFrame(action));
            mouseClick(action);
        }

        function test_a_network_devices_copy_icon_copies_its_address() {
            networkList();
            const copy = icon("nPIXEL/copy");
            const before = [copy.iconName, copy.label];
            paste.text = "";
            clickDeviceAction(panel, copy);
            paste.paste();
            compare(paste.text, "100.64.0.4");
            verify(copy.iconName !== before[0] && copy.label !== before[1], "the icon and its tooltip read the confirmation");
            compare(icon("nGATE/copy").iconName, before[0], "another row's copy keeps its icon");
        }

        // expected-log: tailscale: connect reason=launcher-missing -- the launcher's end the case hands the done
        function test_connect_hands_the_core_the_name_and_dns_name() {
            networkList();
            const action = icon("nATTIC/connect");
            clickDeviceAction(panel, action);
            compare(root.sshCalls, [["attic-nas", "attic-nas.tail-fixture.ts.net"]]);
            compare(find(panel, item => item.objectName === "tailscale-problem"), null, "an accepted connect leaves no problem");
            root.sshDone({ code: 0, reason: null });
            compare(find(panel, item => item.objectName === "tailscale-problem"), null, "a launched terminal leaves no problem");
            root.sshDone({ code: null, reason: "launcher-missing" });
            compare(named("tailscale-problem").text, Reply.line("refused: tui=core/ssh reason=launcher-missing"));
            verify(named("tailscale-problem") instanceof Callout);
            compare(named("tailscale-problem").tone, "danger");
        }

        // expected-log: tailscale: connect refused: tui=core/ssh reason=launcher-missing -- the refusal the stub answers
        function test_a_refused_connect_shows_its_line() {
            networkList();
            root.sshAnswer = "refused: tui=core/ssh reason=launcher-missing";
            clickDeviceAction(panel, icon("nGATE/connect"));
            compare(named("tailscale-problem").text, Reply.line(root.sshAnswer));
        }

        function test_connect_without_ssh_raises_its_requirement() {
            networkList();
            root.sshMissing = true;
            clickDeviceAction(panel, icon("nGATE/connect"));
            compare(root.offers, [["ssh"]]);
            compare(root.sshCalls, [], "no terminal opens while ssh is missing");
        }

        function test_this_device_and_network_devices_share_one_hover_plate() {
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            const device = named("tailscale-this-device");
            const network = named("tailscale-network-devices");
            const child = networkList().rowAt(0);
            compare(device.cursor, network.cursor, "This device belongs to the flyout's row list");
            const cursor = network.cursor;
            cursor.arm();
            mouseMove(network.focusItem, 20, 10);
            compare(cursor.hovered, network.focusItem);
            mouseMove(device, 20, 10);
            compare(cursor.hovered, device);
            mouseMove(network.focusItem, 22, 10);
            compare(cursor.hovered, network.focusItem);
            mouseMove(child, 20, 10);
            mouseMove(child, 22, 10);
            compare(child.cursor.hovered, child);
            compare(cursor.shown, false);
            compare(network.focusItem.active, false);
            mouseMove(device, 22, 10);
            compare(cursor.hovered, device);
            compare(child.cursor.hovered, null);
            compare(network.focusItem.active, false);
            UnitTheme.reset();
        }

        // attic-nas over SSH and pixel over its PeerAPI port, read at 09:14
        // local time.
        readonly property real sinceMs: new Date(2026, 10, 2, 9, 14).getTime()
        function inboundRead() {
            return Logic.inbound(0, "LISTEN 0 128 0.0.0.0:22 0.0.0.0:*\nLISTEN 0 128 0.0.0.0:8080 0.0.0.0:*\n"
                + "ESTAB 0 0 100.64.0.1:22 100.64.0.3:51514\nESTAB 0 0 100.64.0.1:8080 100.64.0.4:40000\n",
                root.snapshot.inboundIndex, Logic.inboundIdle(), sinceMs);
        }
        function test_who_is_connected_reads_each_state_data() {
            return [
                { tag: "read", value: () => inboundRead(), secondary: "2 devices · SSH, port 8080", rows: 2, count: "2", info: false, offer: false },
                { tag: "no one", value: () => Logic.inbound(0, "", root.snapshot.inboundIndex, Logic.inboundIdle(), sinceMs), secondary: "No one right now", rows: 0, count: "", info: false, offer: false },
                { tag: "unread", value: () => Logic.inboundHeld("unread", inboundRead()), secondary: "Could not check connections. VGS checks again while this view is open.", rows: 0, count: "2", info: false, offer: false },
                { tag: "unread zero", value: () => Logic.inboundHeld("unread", Logic.inboundIdle()), secondary: "Could not check connections. VGS checks again while this view is open.", rows: 0, count: "", info: false, offer: false },
                { tag: "userspace", value: () => Logic.inboundHeld("userspace", inboundRead()), secondary: Logic.USERSPACE_TEXT, rows: 0, count: "", info: true, offer: false },
                { tag: "no-ss", value: () => Logic.inboundHeld("no-ss", inboundRead()), secondary: "To see connections, install iproute2.", rows: 0, count: "", info: false, offer: true }
            ];
        }
        function test_who_is_connected_reads_each_state(data) {
            root.inbound = data.value();
            renderedFrame(panel);
            const row = named("tailscale-inbound");
            const badge = find(row, item => item.variant === "unread");
            const barBadge = find(widget, item => item.variant === "unread");
            compare([badge === null, barBadge === null], [data.count === "", data.count === ""]);
            if (badge !== null) {
                compare([badge.text, barBadge.text], [data.count, data.count]);
                compare(badge.color, barBadge.color);
                const icon = badge.parent.parent;
                compare(badge.mapToItem(icon, badge.width / 2, badge.height / 2), Qt.point(icon.width, 0));
            }
            compare([row.text, row.secondary, row.expandable], ["Connected to this device", data.secondary, data.rows > 0]);
            const device = named("tailscale-this-device"), network = named("tailscale-network-devices");
            verify(device.mapToItem(panel, 0, 0).y < row.mapToItem(panel, 0, 0).y && row.mapToItem(panel, 0, 0).y < network.mapToItem(panel, 0, 0).y,
                "the row sits between this device and the network devices");
            compare(find(row, item => item.info !== undefined && item.title === "Connected to this device") !== null, data.info, "the info mark");
            const install = find(row, item => item.text === "Install");
            compare(install !== null, data.offer, "Install");
            if (install !== null) {
                mouseClick(install);
                compare(JSON.stringify(root.offers), JSON.stringify([["ss"]]), "Install raises the ss requirement notice");
            }
            if (data.rows === 0) return;
            row.expanded = true;
            tryVerify(() => find(row, item => item.objectName === "tailscale-inbound-nPIXEL") !== null);
            renderedFrame(panel);
            const attic = named("tailscale-inbound-nATTIC");
            compare([attic.text, attic.secondary, attic.clickable], ["attic-nas", "SSH · seen since 09:14", false]);
            compare(named("tailscale-inbound-nPIXEL").secondary, "Port 8080 · seen since 09:14");
        }
        function test_with_no_reading_no_one_is_drawn() {
            compare(find(panel, item => item.objectName === "tailscale-inbound"), null, "no reading draws no row");
            root.inbound = Logic.inboundHeld("off", Logic.inboundIdle());
            renderedFrame(panel);
            compare(find(panel, item => item.objectName === "tailscale-inbound"), null, "off draws no row");
        }
        function test_tab_reaches_who_is_connected_after_this_device() {
            root.inbound = inboundRead();
            renderedFrame(panel);
            tabTo(item => item !== null && item.text === "desk", "this device");
            keyClick(Qt.Key_Tab);
            compare(focused().text, "Connected to this device");
            keyClick(Qt.Key_Tab);
            compare(focused().text, "Network devices");
        }
        function test_the_pane_lists_who_is_connected_after_this_device() {
            root.inbound = inboundRead();
            const body = openPane();
            const section = findIn(body, "tailscale-inbound-section");
            compare(section.title, "Connected to this device");
            const y = name => findIn(body, name).mapToItem(body, 0, 0).y;
            verify(y("tailscale-device-section") < y("tailscale-inbound-section") && y("tailscale-inbound-section") < y("tailscale-exit-section"),
                "the section sits between This device and Exit node");
            compare(findIn(section, "tailscale-inbound-line").text, "2 devices · SSH, port 8080");
            compare(findIn(section, "tailscale-inbound-nATTIC").secondary, "SSH · seen since 09:14");
        }

        function test_back_and_escape_return_to_the_exit_node_row() {
            const exitRow = named("tailscale-exit-row");
            for (const leave of ["escape", "back"]) {
                root.calls = [];
                exitRow.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
                compare(panel.view, "exit-nodes");
                compare(focused(), named("tailscale-exit-search-field"), "the chooser opens on its search field");
                verify(root.calls.some(entry => entry[0] === "suggest"), "the chooser asks for a suggestion");
                if (leave === "escape") keyClick(Qt.Key_Escape);
                else mouseClick(named("tailscale-back"));
                compare(panel.view, "main", leave);
                tryCompare(root.Window.window, "activeFocusItem", exitRow);
            }
        }

        function test_a_country_opens_and_returns_to_its_row() {
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const countries = named("tailscale-exit-countries");
            tabTo(item => within(item, countries), "the Mullvad list");
            const sweden = Logic.countryRows(root.snapshot.exitNodes).findIndex(row => row.code === "SE");
            while (countries.current !== sweden) keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Return);
            compare(panel.view, "country");
            tryVerify(() => within(focused(), named("tailscale-exit-cities")), 1000, "the cities take the keys");
            keyClick(Qt.Key_Escape);
            compare(panel.view, "exit-nodes");
            tryVerify(() => within(focused(), countries) && focused().visible, 1000, "the keys return to the countries");
            compare(countries.currentKey, "SE", "the keys return to Sweden");
            compare(root.actions, [], "opening a country changes nothing");
        }

        // The suggestion is read after the chooser opens, so Recommended is
        // listed above None after the view first drew None alone; Down
        // from the search field lands on Recommended, the first row, then
        // and after the keyboard chose None.
        function test_down_from_the_search_field_reaches_a_later_recommended() {
            root.suggested = false;
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const top = named("tailscale-exit-top");
            compare(top.rows.map(row => row.key), ["none"], "the chooser opens before the suggestion");
            root.suggested = true;
            compare(top.rows.map(row => row.key), ["recommended", "none"], "Recommended is listed first");
            compare(focused(), named("tailscale-exit-search-field"));
            keyClick(Qt.Key_Down);
            verify(within(focused(), top), "Down from the search field reaches the top list");
            compare(top.currentKey, "recommended", "Down from the search field lands on Recommended");
            // A later Down from the field lands on the top again, not on
            // the row the keyboard last chose.
            keyClick(Qt.Key_Down);
            compare(top.currentKey, "none");
            named("tailscale-exit-search-field").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Down);
            compare(top.currentKey, "recommended", "a later Down from the search field lands on Recommended");
        }

        // The main view, short enough to scroll, reveals the Exit node row;
        // the Exit nodes view then opens at its top, Recommended first.
        function test_the_exit_nodes_view_opens_at_its_top() {
            panel.height = 300;
            const area = find(panel, item => item.scrollArea !== undefined).scrollArea;
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            tryVerify(() => area.contentY > 0, 1000, "the main view scrolls to the Exit node row");
            keyClick(Qt.Key_Return);
            compare(panel.view, "exit-nodes");
            renderedFrame(panel);
            compare(area.contentY, 0, "the Exit nodes view opens at its top");
        }

        // design VGS-1923 § 4: the card keeps its height or grows while the
        // chooser shows, and the main view fits its content again.
        function test_the_card_keeps_its_height_while_the_chooser_shows() {
            const fitted = panel.implicitHeight;
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const opened = panel.implicitHeight;
            verify(opened >= fitted, "the chooser opens no shorter than the main view: " + opened + " < " + fitted);
            for (const key of [Qt.Key_Z, Qt.Key_U, Qt.Key_R, Qt.Key_X]) {
                keyClick(key);
                verify(panel.implicitHeight >= opened, "a search keeps the card's height: " + panel.implicitHeight + " < " + opened);
            }
            keyClick(Qt.Key_Escape);
            compare(panel.view, "main");
            // The shown body lays its rows out on the next polish.
            tryCompare(panel, "implicitHeight", fitted, 1000, "the main view fits its content again");
        }

        // Tailscale stopping, as from another client, ends every choice.
        function test_tailscale_stopping_leaves_the_chooser_data() {
            return [
                { tag: "ready returns to header", checking: false },
                { tag: "checking returns to body without a late focus steal", checking: true }
            ];
        }
        function test_tailscale_stopping_leaves_the_chooser(data) {
            const body = find(panel, item => item.focusExitRow !== undefined);
            const frame = find(panel, item => item.switches !== undefined);
            verify(body !== null && frame !== null);
            const connect = Array.from(frame.switches).find(entry => entry.objectName === "tailscale-switch");
            verify(connect !== undefined, "the pane names the Tailscale switch");
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(panel.view, "exit-nodes");
            const search = named("tailscale-exit-search-field");
            const chooser = named("tailscale-exit-nodes");
            compare(focused(), search);
            root.checkingSetup = data.checking;
            compare(stub.status.values.tailscale.checkingSetup, data.checking);
            compare(body.lockReason !== "", data.checking, "the handoff's access state is set before Stopped");
            const trace = [];
            function snapshot(stage) {
                const current = focused();
                const state = { stage: stage, state: stub.status.values.tailscale.state,
                    checkingSetup: stub.status.values.tailscale.checkingSetup,
                    writable: stub.status.values.tailscale.writable, lockReason: body.lockReason,
                    view: panel.view, headerPresent: connect.control !== null,
                    headerEnabled: connect.control !== null && connect.control.enabled,
                    headerVisible: connect.control !== null && connect.control.visible,
                    bodyVisible: body.visible, bodyFocused: current === body,
                    headerFocused: current !== null && current === connect.control, searchFocused: search.activeFocus,
                    chooserFocused: chooser.activeFocus,
                    focusText: current === null ? null : current.text,
                    focusName: current === null ? null : current.Accessible.name };
                trace.push(state);
                return state;
            }
            snapshot("before-stop");
            root.backend = "Stopped";
            tryCompare(panel, "view", "main");
            // Let the production deferred handoff run while the fixture
            // holds its declared access state, before clearing Checking.
            tryVerify(() => focused() !== search, 1000, "the main view takes the keyboard from the hidden search");
            const landed = focused();
            const handoff = snapshot("handoff");
            if (data.checking) root.checkingSetup = false;
            tryCompare(body, "lockReason", "");
            renderedFrame(panel);
            snapshot("ready-after-handoff");
            console.info("tailscale-stop-focus-trace " + JSON.stringify({ tag: data.tag, states: trace }));

            const header = connect.control;
            verify(header !== null, "the stopped main view shows its header switch");
            const expected = data.checking ? body : header;
            compare(landed, expected, "the declared access state selects the exact main target");
            compare(handoff.checkingSetup, data.checking, "Checking stays held through the actual handoff");
            compare(handoff.bodyVisible, true);
            compare(handoff.searchFocused, false, "the hidden chooser search gives up focus");
            compare(handoff.chooserFocused, false, "the hidden chooser gives up focus");
            compare(focused(), expected, "a later ready publication never steals the placed focus");
            if (!data.checking) compare(header.Accessible.name, "Tailscale");
        }

        function findIn(item, name) {
            const found = find(item, child => child.objectName === name);
            verify(found !== null, "the pane shows " + name);
            return found;
        }
        function openPane() {
            panel.visible = false;
            const body = createTemporaryObject(paneBody, root);
            body.open();
            renderedFrame(body);
            return body;
        }

        function test_the_pane_keeps_the_interval_without_tailscale() {
            root.tailscaleMissing = true;
            const body = openPane();
            const poll = findIn(body, "tailscale-poll");
            verify(poll.visible && poll.enabled);
            poll.activated(2);
            compare(root.calls[root.calls.length - 1], ["pollSeconds", 60]);
        }

        function test_device_labels_values_and_copy_actions_share_their_baseline() {
            const body = openPane();
            const section = findIn(body, "tailscale-device-section");
            const texts = displayedTextItems(section);
            const text = words => texts.find(item => displayedText(item) === words);
            const baseline = item => item.mapToItem(section, 0, item.baselineOffset).y;
            for (const [label, value, action] of [
                ["Name", "desk", ""],
                ["Tailscale address", "100.64.0.1", "tailscale-self-address"],
                ["DNS name", "desk.tail-fixture.ts.net", "tailscale-self-dns"]
            ]) {
                const name = find(section, item => item instanceof InfoButton && item.title === label)?.labelItem;
                const reading = text(value);
                verify(name !== undefined && reading !== undefined, label + " shows its value");
                fuzzyCompare(baseline(reading), baseline(name), 0.01, label + " and its value share a baseline");
                if (action !== "") {
                    const copy = findIn(section, action);
                    fuzzyCompare(baseline(copy), baseline(name), 0.01, label + " and Copy share a baseline");
                }
            }
        }

        function test_the_pane_shows_its_lists_in_open_sections() {
            compare(named("tailscale-network-devices").expanded, false, "the flyout opens its devices closed");
            const body = openPane();
            for (const name of ["tailscale-accounts-card", "tailscale-device-section", "tailscale-exit-section",
                "tailscale-network-section", "tailscale-admin-section", "tailscale-updates-section"])
                verify(findIn(body, name).visible, name + " is open");
            compare(findIn(body, "tailscale-accounts").rows.map(row => row.key), ["a1", "a2"]);
            compare(findIn(body, "tailscale-devices").rows.map(row => row.key), ["nGATE", "nPIXEL", "nATTIC"]);
            findIn(body, "tailscale-self-address");
            findIn(body, "tailscale-self-dns");
        }

        function test_the_pane_keeps_the_account_while_waiting_for_approval() {
            root.backend = "NeedsMachineAuth";
            tryVerify(() => find(panel, item => item.objectName === "tailscale-approval-console") !== null, 1000, "the flyout shows the approval step");
            verify(named("tailscale-accounts-card").visible, "accounts remain available while approval waits");
            const body = openPane();
            findIn(body, "tailscale-accounts-card");
            findIn(body, "tailscale-accounts");
            findIn(body, "tailscale-device-section");
            findIn(body, "tailscale-self-address");
            findIn(body, "tailscale-self-dns");
            compare(find(body, item => item.objectName === "tailscale-exit-section"), null);
            compare(find(body, item => item.objectName === "tailscale-network-section"), null);
        }

        // Stopping hides the inline chooser and returns its held keyboard.
        function test_tailscale_stopping_returns_the_panes_keyboard() {
            const body = openPane();
            const sweden = findIn(body, "tailscale-exit-country-SE");
            sweden.focusItem.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            verify(sweden.expanded);
            keyClick(Qt.Key_Tab);
            const cities = findIn(body, "tailscale-exit-country-cities-SE");
            tryVerify(() => within(focused(), cities), 1000, "the inline cities take the keys");
            root.backend = "Stopped";
            tryVerify(() => focused() === body.initialFocus, 1000, "the keys go where the pane opens");
            verify(focused().visible, "the keys rest on a shown item");
            compare(focused().Accessible.name, "Tailscale");
        }

        function test_the_panes_chooser_keeps_the_keyboard_on_a_shown_row() {
            const body = openPane();
            const sweden = findIn(body, "tailscale-exit-country-SE");
            sweden.focusItem.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            verify(sweden.expanded, "Return expands the country in place");
            compare(focused(), sweden.focusItem);
            keyClick(Qt.Key_Tab);
            const cities = findIn(body, "tailscale-exit-country-cities-SE");
            tryVerify(() => focused().visible && within(focused(), cities), 1000, "Tab enters the inline cities");
            keyClick(Qt.Key_Down);
            compare(cities.currentKey, "city:GOT");
            keyClick(Qt.Key_Tab, Qt.ShiftModifier);
            compare(focused(), sweden.focusItem, "Shift+Tab returns to the country");
            keyClick(Qt.Key_Return);
            verify(!sweden.expanded, "Return collapses the country");
            verify(focused().visible);
            const field = findIn(body, "tailscale-inline-search");
            field.forceActiveFocus(Qt.TabFocusReason);
            for (const key of [Qt.Key_X, Qt.Key_Y, Qt.Key_Z]) keyClick(key);
            const empty = findIn(body, "tailscale-exit-no-match");
            const clear = find(empty, item => item.text === "Clear search" && item.clicked !== undefined);
            verify(clear !== null, "the empty search offers Clear search");
            clear.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(field.text, "");
            tryVerify(() => focused().visible && within(focused(), field), 1000, "Clear search returns the keys to the search field");
        }

        // A one-city country chooses, so a lock refuses it; a country with
        // cities opens, which changes nothing, so it still works.
        function test_a_lock_refuses_a_one_city_country_and_opens_a_country() {
            panel.visible = false;
            const made = createTemporaryObject(chooserAlone, root);
            made.chooser.exitNodes = root.snapshot.exitNodes;
            made.chooser.disabledReason = "Only an administrator can change Tailscale.";
            const spy = createTemporaryObject(chooseSpy, root, { target: made.chooser });
            const countries = find(made, item => item.objectName === "tailscale-exit-countries");
            countries.current = countries.rows.findIndex(row => row.code === "CH");
            countries.focusCurrent(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Space);
            compare(spy.count, 0, "Enter or Space on a locked one-city country chooses nothing");
            compare(made.chooser.country, "");
            countries.current = countries.rows.findIndex(row => row.code === "SE");
            countries.focusCurrent(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(made.chooser.country, "SE", "a country with cities opens under the lock");
        }

        // Mullvad's cities, enough that one letter matches past the ceiling.
        function manyNodes() {
            const countries = [];
            for (let c = 0; c < 15; c++) {
                const cities = [];
                for (let k = 0; k < 4; k++) {
                    const n = c * 4 + k;
                    cities.push({ code: "C" + n, name: (n % 2 === 0 ? "London " : "Oslo ") + n, id: "city" + n, target: "t" + n, active: false });
                }
                countries.push({ code: "K" + c, name: "Land " + c, best: { id: cities[0].id, city: cities[0].name }, cities: cities });
            }
            return { own: [], countries: countries, cityCount: 60 };
        }

        // A narrower search drops rows and keeps the others' items, and a
        // wider one keeps them again; at most SEARCH_MAX rows draw.
        function test_a_search_keeps_its_rows_and_draws_at_most_its_ceiling() {
            panel.visible = false;
            const made = createTemporaryObject(chooserAlone, root);
            made.chooser.exitNodes = manyNodes();
            made.field.text = "o";
            const list = find(made, item => item.objectName === "tailscale-exit-search");
            compare(list.rows.length, Logic.SEARCH_MAX, "the search draws at most its ceiling");
            verify(made.chooser.searchMatches.length > Logic.SEARCH_MAX, "the stand-in matches past the ceiling");
            verify(find(made, item => item.objectName === "tailscale-exit-search-more") !== null, "the list says it shows the first matches");
            const items = {};
            for (let index = 0; index < list.count; index++) items[list.rows[index].key] = list.rowAt(index);
            made.field.text = "on";
            const kept = [];
            for (let index = 0; index < list.count; index++) {
                const key = list.rows[index].key;
                if (items[key] === undefined) continue;
                compare(list.rowAt(index), items[key], "a narrower search keeps the row of " + key);
                kept.push(key);
            }
            verify(kept.length > 0, "the narrower search keeps rows");
            made.field.text = "o";
            for (const key of kept) {
                const index = list.rows.findIndex(row => row.key === key);
                compare(list.rowAt(index), items[key], "a wider search keeps the row of " + key);
            }
            made.field.text = "london 1";
            verify(list.rows.length <= Logic.SEARCH_MAX && list.rows.length > 0);
            compare(find(made, item => item.objectName === "tailscale-exit-search-more"), null, "a search within the ceiling draws no count");
        }

        // expected-log: tailscale: refused: exit-node=offline -- the view logs the service's refusal
        function test_an_offline_node_of_your_own_is_refused() {
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const own = named("tailscale-exit-own");
            const attic = own.rows.findIndex(row => row.id === "nATTIC");
            verify(attic !== -1, "the offline node is listed");
            own.current = attic;
            own.focusCurrent(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(root.actions, [], "no set runs");
            compare(named("tailscale-exit-problem").text, Logic.replyText("refused: exit-node=offline"));
            verify(named("tailscale-exit-problem") instanceof Callout);
            compare(named("tailscale-exit-problem").tone, "danger");
            compare(panel.view, "exit-nodes", "the chooser stays");
        }

        function test_a_search_shows_matching_cities_flat() {
            named("tailscale-exit-row").forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            keyClick(Qt.Key_Z);
            keyClick(Qt.Key_U);
            keyClick(Qt.Key_R);
            compare(named("tailscale-exit-search").rows.map(row => row.id), ["mZRH"]);
            keyClick(Qt.Key_X);
            verify(find(panel, item => item.objectName === "tailscale-exit-search") === null, "no row matches");
            named("tailscale-exit-no-match");
        }
    }
}
