import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.power" as Power

// Exercise the shipped views with the Power status and IPC contract.
Item {
    id: root
    width: 800
    height: 1000

    Component {
        id: flyout
        Power.Panel { width: 360; height: implicitHeight }
    }
    Component {
        id: section
        Power.Pane { width: 700; height: implicitHeight }
    }
    Component {
        id: menu
        Power.Overlay { anchors.fill: parent }
    }

    UnitCase {
        name: "powerView"
        when: windowShown

        // The views are lazy; the first theme read attaches UnitTheme's source.
        function init() { void Theme.color; UnitTheme.reset(); }
        function descendants(item) {
            let out = [];
            for (const child of item.children) out = out.concat([child], descendants(child));
            return out;
        }
        function shell(battery) {
            return {
                status: { values: { power: { battery: battery, profile: { available: true, active: "balanced", choices: ["power-saver", "balanced", "performance"] } } }, rows: [],
                    requirements: [], setupLifecycle: { enabled: true, startState: "running", failureExplanation: "" } },
                idle: { stages: [] }, idleSettings: { fields: [] }, manifest: { id: "vgs.power", schema: {} },
                settings: { wakeOnLan: false },
                manager: { plugins: [] }, requirements: { missing: [] },
                hyprland: { displayWake: { keyPress: "enabled", pointerMovement: "enabled" } }
            };
        }
        function battery(state) {
            return { present: true, level: 64, charging: state === "charging", state: state, secondsToEmpty: 7200, secondsToFull: 3600 };
        }
        function test_replacing_an_idle_owner_drops_its_draft_at_the_same_time() {
            const scope = shell(battery("discharging"));
            const writes = [];
            const spec = { type: "number", label: "Dim after", min: 0, max: 3600, step: 30, unit: "seconds" };
            const dim = { stage: "dim", plugin: "vgs.displays", setting: "dimAfterSeconds", identity: "displays",
                reason: "", immediately: 0, value: 120, spec: spec };
            const brightness = { type: "number", label: "Dimmed brightness", page: "vgs.power",
                min: 1, max: 90, step: 1, unit: "%", presets: [{ value: 30 }], allowCustom: true };
            scope.manager.plugins = [{ id: dim.plugin, schema: { dimPercent: brightness }, settings: { dimPercent: 30 } }];
            scope.idleSettings = { fields: [dim], set: (stage, seconds, identity) => {
                writes.push([stage, seconds, identity]);
                return "ok";
            } };
            const view = createTemporaryObject(section, root, { shell: scope });
            verify(view !== null && renderedFrame(view));
            const time = () => descendants(view).find(item => item instanceof IdleTimeField && item.visible);
            const companion = () => descendants(view).find(item => item instanceof SettingField && item.key === "dimPercent" && item.visible);
            const old = time();
            verify(old !== undefined && companion() !== undefined);
            old.chooseCustom();
            const draft = descendants(old).find(item => item instanceof TextInput && item.visible);
            verify(draft !== undefined);
            draft.text = "3.5";
            verify(old.edited);

            const replacement = Object.assign({}, dim, { plugin: "acme.power-dim", setting: "dimAfter", identity: "fixture" });
            view.shell = Object.assign({}, scope, { idleSettings: Object.assign({}, scope.idleSettings, { fields: [replacement] }) });
            tryVerify(() => time() !== undefined && time().field.identity === "fixture");
            verify(time() !== old);
            compare(time().value, 120);
            compare(time().edited, false);
            compare(time().customVisible, false);
            verify(companion() === undefined);
            time().save();
            compare(writes, []);
            const select = descendants(time()).find(item => item instanceof Select);
            select.choose(1);
            compare(writes, [["dim", 60, "fixture"]]);
        }

        function test_focused_menu_draws_the_window_border_and_hold_hint() {
            const scope = shell(battery("discharging"));
            scope.status.values.actions = { state: "ready", offered: ["logout", "suspend", "poweroff"] };
            scope.surfaces = { hide: () => "ok" };
            const view = createTemporaryObject(menu, root, { shell: scope });
            verify(view !== null);
            view.Window.window.requestActivate();
            view.initialFocus.forceActiveFocus();
            tryCompare(view.initialFocus, "activeFocus", true);
            verify(renderedFrame(view));

            const card = view.children.find(item => item instanceof Surface);
            verify(card !== undefined);
            const image = grabImage(view);
            const centre = Math.floor(card.x + card.width / 2);
            const top = Math.round(card.y);
            for (let offset = 1; offset <= Theme.hyprland.border.size; offset++)
                compare(image.pixel(centre, top - offset), Qt.color(Theme.color.accent), "active window border");
            verify(!Qt.colorEqual(image.pixel(centre, top - Theme.hyprland.border.size - 1), Theme.color.accent));

            const items = descendants(card);
            verify(!items.some(item => item instanceof KeyCaps));
            const instruction = items.find(item => item instanceof Label && item.role === "hint" && item.visible);
            verify(instruction !== undefined);
            keyClick(Qt.Key_Down);
            compare(view.selected, "logout");
            compare(instruction.text, "Hold to log out");
            keyClick(Qt.Key_End);
            compare(view.selected, "poweroff");
            compare(instruction.text, "Hold to shut down");
        }
        function test_wake_status_while_the_pane_survives_data() {
            return [
                { tag: "service waiting", startState: "starting", cause: "", value: null, reading: "checking" },
                { tag: "service failed", startState: "failed", cause: "Service fixture failure", value: null, reading: "unavailable" },
                { tag: "probe pending", startState: "running", cause: "", value: { text: "Working", pending: true }, reading: "checking" }
            ];
        }
        function test_wake_status_while_the_pane_survives(data) {
            const scope = shell(battery("discharging"));
            scope.status.setupLifecycle = { enabled: true, startState: data.startState, failureExplanation: data.cause };
            scope.status.rows = [{ key: "wakeSources", label: "Wake devices", type: "state", placement: "setup", setup: "required",
                report: data.value === null ? "unreported" : "reported", tone: "", value: data.value, info: "", hint: "" }];
            const view = createTemporaryObject(section, root, { shell: scope });
            verify(view !== null && renderedFrame(view));
            const warning = descendants(view).find(item => item instanceof SetupWarning && item.label === "Wake devices" && item.setupBlock !== null);
            verify(warning !== undefined);
            compare(warning.setupBlock[0].state, data.reading);
            compare(warning.setupBlock[0].pageReference, null);
            if (data.cause !== "") compare(warning.setupBlock[0].explanation, data.cause);
        }
        function test_absence_hides_only_the_wake_row() {
            const scope = shell(battery("discharging"));
            scope.status.rows = [{ key: "wakeSources", label: "Wake devices", type: "state", placement: "setup", setup: "required",
                report: "reported", tone: "success", value: { text: "Nothing can wake it" }, info: "", hint: "" }];
            scope.status.values.power.wakeAbsent = true;
            const view = createTemporaryObject(section, root, { shell: scope });
            verify(view !== null && renderedFrame(view));
            const wake = descendants(view).find(item => item instanceof Field && item.label === "Wake devices");
            verify(wake !== undefined && !wake.visible);
            scope.status.values.power.wakeAbsent = false;
            scope.status.rows[0] = Object.assign({}, scope.status.rows[0], { tone: "info", action: { offered: true } });
            view.shell = Object.assign({}, scope);
            tryCompare(wake, "visible", true);
            verify(descendants(wake).some(item => item instanceof Button && item.visible));
        }

        function test_wake_retry_names_the_exact_setup_step() {
            const scope = shell(battery("discharging"));
            let finish;
            const requests = [];
            scope.surfaces = { openPage: (page, tab, done) => {
                requests.push([page, tab]);
                finish = done;
                return "ok";
            } };
            const view = createTemporaryObject(section, root, { shell: scope });
            verify(view !== null);
            view.openWakeSetup("vgs.power", "Settings/wakeSources");
            finish("refused: page-open=cancelled");
            const retry = descendants(view).find(item => item instanceof LinkText && item.visible && item.references.links.length > 0
                && item.text === view.problem);
            verify(retry !== undefined);
            const target = retry.references.links[0];
            compare([target.page, target.tab], ["vgs.power", "Settings/wakeSources"]);
            retry.pageActivated(target.page, target.tab);
            compare(requests, [["vgs.power", "Settings/wakeSources"], ["vgs.power", "Settings/wakeSources"]]);
        }
        function test_stay_awake_switch_data() {
            return [
                { tag: "flyout", component: flyout },
                { tag: "section", component: section }
            ];
        }
        function test_stay_awake_switch(data) {
            const calls = [];
            function scope(active) {
                const value = shell(battery("discharging"));
                value.status.values.power.stayAwake = { active: active };
                value.ipc = { call: (verb, state) => { calls.push([verb, state]); return "ok"; } };
                return value;
            }
            const view = createTemporaryObject(data.component, root, { shell: scope(false) });
            verify(view !== null);
            verify(renderedFrame(view));
            const awake = descendants(view).find(item => item instanceof Power.StayAwake);
            verify(awake !== undefined);
            const controls = descendants(awake).filter(item => item.visible && (item instanceof Switch || item instanceof Button || item instanceof Select));
            compare(controls.length, 1);
            const toggle = controls[0];
            verify(toggle instanceof Switch);
            compare(toggle.Accessible.name, awake.label || toggle.text);
            verify(toggle.Accessible.name.length > 0);
            compare(toggle.checked, false);
            mouseClick(toggle);
            compare(calls, [["stay-awake", "on"]]);
            compare(toggle.checked, false, "only published state changes the switch");
            view.shell = scope(true);
            tryCompare(toggle, "checked", true);
            toggle.forceActiveFocus();
            verify(toggle.activeFocus);
            keyClick(Qt.Key_Space);
            compare(calls, [["stay-awake", "on"], ["stay-awake", "off"]]);
            view.shell = scope(false);
            tryCompare(toggle, "checked", false);
        }
        function test_stay_awake_label_first_data() { return test_stay_awake_switch_data(); }
        function test_stay_awake_label_first(data) {
            const view = createTemporaryObject(data.component, root, { shell: shell(battery("discharging")) });
            verify(view !== null && renderedFrame(view));
            const awake = descendants(view).find(item => item instanceof Power.StayAwake);
            const toggle = descendants(awake).find(item => item instanceof Switch);
            const label = displayedTextItems(awake).find(item => displayedText(item) === toggle.Accessible.name);
            verify(label !== undefined);
            const labelInk = displayedTextRenderer(label);
            verify(labelInk.mapToItem(view, labelInk.leftPadding, 0).x < toggle.indicator.mapToItem(view, 0, 0).x, "the label starts before the switch track");
        }
        // Stay awake carries no caption in any state; only a failed change shows a line.
        function test_stay_awake_hint_data() {
            const out = [];
            for (const view of test_stay_awake_switch_data())
                for (const state of [
                    { name: "off", battery: "charging", active: false, reply: "ok", error: "" },
                    { name: "on", battery: "charging", active: true, reply: "ok", error: "" },
                    { name: "on battery", battery: "discharging", active: true, reply: "ok", error: "" },
                    { name: "battery critically low", battery: "discharging", active: false, reply: "refused: stay-awake=battery-critical",
                        error: "The battery is too low for Stay awake. Charge it and try again." }
                ]) out.push(Object.assign({ tag: view.tag + " " + state.name, component: view.component }, state));
            return out;
        }
        function test_stay_awake_hint(data) {
            const value = shell(battery(data.battery));
            value.status.values.power.stayAwake = { active: data.active };
            value.ipc = { call: () => data.reply };
            const view = createTemporaryObject(data.component, root, { shell: value });
            verify(view !== null && renderedFrame(view));
            const awake = descendants(view).find(item => item instanceof Power.StayAwake);
            compare(awake.hint, "");
            if (data.reply !== "ok") {
                ignoreWarning("power: stay-awake " + data.reply);
                mouseClick(descendants(awake).find(item => item instanceof Switch));
            }
            compare(awake.error, data.error);
            const lines = displayedTextItems(awake).filter(item => item instanceof LinkText && item.role === "hint" && displayedText(item) !== "");
            compare(lines.map(item => displayedText(item)), data.error === "" ? [] : [data.error]);
        }
        function test_battery_state_icon_data() {
            return [
                { tag: "full", battery: battery("fully-charged"), icon: "battery-full", tone: "success" },
                { tag: "charging", battery: battery("charging"), icon: "battery-charging", tone: "accent" },
                { tag: "discharging", battery: battery("discharging"), icon: "battery-medium", tone: "textMuted" },
                { tag: "pending", battery: battery("pending-charge"), icon: "battery-warning", tone: "warning" },
                { tag: "present", battery: battery("unknown"), icon: "battery", tone: "textMuted" }
            ];
        }
        function test_battery_state_icon(data) {
            const view = createTemporaryObject(flyout, root, { shell: shell(data.battery) });
            verify(view !== null);
            verify(renderedFrame(view));
            const field = descendants(view).find(item => item instanceof Field && item.label === "Battery");
            verify(field !== undefined && field.visible);
            const icons = descendants(field).filter(item => item instanceof Icon && item.visible);
            compare(icons.length, 1);
            compare(icons[0].name, data.icon);
            compare(icons[0].color, Qt.color(Theme.color[data.tone]));
            compare(icons[0].size, Theme.icon.size.sm);
            const text = icons[0].parent.children.find(item => item instanceof Label);
            verify(icons[0].x + icons[0].width < text.x);
            compare(icons[0].y, text.topForLeadingIcon(icons[0].height));
            const key = displayedTextRenderer(semanticLabelItems(field)[0]);
            const level = field.control[0].children.find(item => item instanceof Label);
            const labelPoint = key.mapToItem(view, 0, key.capTop());
            const valuePoint = level.mapToItem(view, 0, level.capTop());
            verify(Math.abs(labelPoint.x - valuePoint.x) <= 1, "the battery reading starts at the label's edge");
            verify(valuePoint.y > labelPoint.y, "the battery reading is below its label");
        }
        function test_no_battery_row_data() { return test_stay_awake_switch_data(); }
        function test_no_battery_row(data) {
            const absent = { present: false, level: 0, charging: false, state: "absent", secondsToEmpty: 0, secondsToFull: 0 };
            const view = createTemporaryObject(data.component, root, { shell: shell(absent) });
            verify(view !== null && renderedFrame(view));
            verify(!descendants(view).some(item => item instanceof Field && item.label === "Battery" && item.visible));
            if (data.component === flyout) {
                verify(!descendants(view).some(item => item instanceof ProgressBar && item.visible));
                const awake = descendants(view).find(item => item instanceof Power.StayAwake);
                compare(awake.y, 0, "the hidden battery group reserves no room");
            }
        }
        // The three readings of a computer's one battery, with a made-up day.
        function readings(history, changes) {
            const scope = shell(battery("discharging"));
            Object.assign(scope.status.values.power, { soleBattery: true, health: 91, lastSleep: { ended: Date.now() / 1000 - 60, seconds: 25920, used: 4 } }, changes);
            scope.status.values.power.chargeLimit = { supported: true, enabled: true, end: 80, pending: false, problem: "" };
            scope.status.values.batteryHistory = history;
            return scope;
        }
        function day() {
            const values = [];
            for (let i = 0; i < 24; i++) values.push(i > 5 && i < 12 ? null : 40 + i);
            return { state: "ready", start: 1767268800, values: values };
        }
        function shownFields(view) { return descendants(view).filter(item => item instanceof Field && item.visible).map(item => item.label); }
        function test_battery_readings_data() {
            return [
                { tag: "all", history: day(), changes: {}, chart: true, fields: ["Battery", "Battery health", "Last sleep on battery"] },
                { tag: "no health", history: day(), changes: { health: null }, chart: true, fields: ["Battery", "Last sleep on battery"] },
                { tag: "a sleep that used little", history: day(), changes: { lastSleep: { ended: 1767268800, seconds: 43140, used: 0 } }, chart: true, fields: ["Battery", "Battery health", "Last sleep on battery"] },
                { tag: "no sleep", history: day(), changes: { lastSleep: null }, chart: true, fields: ["Battery", "Battery health"] },
                { tag: "reading", history: null, changes: {}, chart: false, fields: ["Battery", "Battery health", "Last sleep on battery"] },
                { tag: "no earlier readings", history: { state: "empty" }, changes: {}, chart: false, says: "No earlier readings", fields: ["Battery", "Battery health", "Last sleep on battery"] },
                { tag: "history unread", history: { state: "failed" }, changes: {}, chart: false, fields: ["Battery", "Battery health", "Last sleep on battery"] }
            ];
        }
        function test_battery_readings(data) {
            const whole = createTemporaryObject(flyout, root, { shell: readings(day(), {}) });
            const view = createTemporaryObject(flyout, root, { shell: readings(data.history, data.changes) });
            verify(renderedFrame(view) && renderedFrame(whole));
            compare(shownFields(view).filter(label => label !== "Charge limit" && label !== "Stay awake"), data.fields);
            compare(descendants(view).filter(item => item instanceof LevelChart && item.visible).length, data.chart ? 1 : 0);
            if (data.says !== undefined) verify(displayedTextItems(view).some(item => displayedText(item) === data.says), "the chart's room says why it is empty");
            const chartRoom = panel => descendants(panel).find(item => item instanceof LevelChart).parent.height;
            compare(chartRoom(view), chartRoom(whole), "the chart's room keeps its height in every state");
            // Compare flyout heights only when the chart alone changes.
            // A dated sleep reading can wrap where "today" fits on one line.
            if (Object.keys(data.changes).length === 0)
                compare(view.implicitHeight, whole.implicitHeight, "changing the chart alone keeps the flyout height");
            // The cap fits a laptop screen of 768 lines under the bar.
            verify(whole.implicitHeight < Theme.size.panel.maxHeight, "the whole flyout stands without scrolling: " + whole.implicitHeight);
        }
        function test_two_batteries_or_none_show_no_reading() {
            const view = createTemporaryObject(flyout, root, { shell: readings(day(), { soleBattery: false }) });
            verify(renderedFrame(view));
            verify(!descendants(view).some(item => item instanceof LevelChart && item.visible));
            compare(shownFields(view).filter(label => label.indexOf("Battery") === 0 || label.indexOf("Last") === 0), ["Battery"]);
        }
        function test_the_chart_reads_its_hour_and_asks_once_per_opening() {
            const scope = readings(day(), {}), calls = [];
            scope.ipc = { call: (verb, arg) => { calls.push([verb, arg]); return "ok"; } };
            const view = createTemporaryObject(flyout, root, { shell: scope });
            verify(renderedFrame(view));
            view.open("{}");
            const chart = descendants(view).find(item => item instanceof LevelChart);
            const heading = displayedTextItems(view).find(item => displayedText(item) === "Last 24 hours");
            const height = view.implicitHeight;
            mouseMove(chart, chart.width * 2.5 / 24, chart.height / 2);
            tryCompare(chart, "currentIndex", 2);
            const words = Timestamp.clock((1767268800 + 7200) * 1000) + " to " + Timestamp.clock((1767268800 + 10800) * 1000) + ", 42%";
            const hour = displayedTextItems(view).find(item => displayedText(item) === words);
            verify(hour !== undefined, "the hour's words stand in the heading's line");
            compare(chart.Accessible.name, "Last 24 hours, " + words);
            compare(view.implicitHeight, height);
            mouseMove(chart, chart.width * 8.5 / 24, chart.height / 2);
            tryCompare(chart, "currentIndex", 8);
            verify(heading.mapToItem(view, heading.implicitWidth, 0).x + Theme.stack.inline <= hour.mapToItem(view, 0, 0).x, "the longest words clear the heading");
            view.close();
            compare(calls, [["history", "open"], ["history", "close"]]);
        }
        function test_stay_awake_spacing() {
            const view = createTemporaryObject(flyout, root, { shell: shell(battery("charging")) });
            verify(view !== null);
            verify(renderedFrame(view));
            const all = descendants(view);
            const awake = all.find(item => item instanceof Power.StayAwake);
            const progress = all.find(item => item instanceof ProgressBar && item.visible);
            const tiles = all.find(item => item instanceof TileGroup);
            compare(awake.mapToItem(view, 0, 0).y - (progress.mapToItem(view, 0, 0).y + progress.height), Theme.stack.group);
            compare(awake.topPadding, 0, "the row after the battery group adds no private inset");
            compare(tiles.mapToItem(view, 0, 0).y - (awake.mapToItem(view, 0, 0).y + awake.height), Theme.stack.group);
        }
    }
}
