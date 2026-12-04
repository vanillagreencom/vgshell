import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.power" as Power

// The shipped flyout and System section use the same field-height action.
// The flyout draws exactly one battery-state icon, including without a
// battery. Inputs are the six states UPower publishes through the service.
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
                manager: { plugins: [] }, requirements: { missing: [] },
                hyprland: { displayWake: { keyPress: "enabled", pointerMovement: "enabled" } }
            };
        }
        function battery(state) {
            return { present: true, level: 64, charging: state === "charging", state: state, secondsToEmpty: 7200, secondsToFull: 3600 };
        }
        function test_focused_menu_draws_the_window_border_and_hold_hint() {
            const scope = shell(battery("discharging"));
            scope.status.values.actions = { state: "ready", offered: ["logout", "suspend"] };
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

            const hints = descendants(card).find(item => item instanceof KeyHints);
            verify(hints !== undefined);
            compare(hints.hints.length, 1);
            compare(hints.hints[0].keys, ["Space", "Enter"]);
            compare(hints.hints[0].text, "Hold 2 s");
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
            scope.status.rows = [{ key: "wakeSources", label: "Wake sources", type: "state", placement: "setup", setup: "required",
                report: data.value === null ? "unreported" : "reported", tone: "", value: data.value, info: "", hint: "" }];
            const view = createTemporaryObject(section, root, { shell: scope });
            verify(view !== null && renderedFrame(view));
            const warning = descendants(view).find(item => item instanceof SetupWarning && item.label === "Wake sources" && item.setupBlock !== null);
            verify(warning !== undefined);
            compare(warning.setupBlock[0].state, data.reading);
            compare(warning.setupBlock[0].pageReference, null);
            if (data.cause !== "") compare(warning.setupBlock[0].explanation, data.cause);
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
            view.openWakeSetup("vgs.power", "Setup/wakeSources");
            finish("refused: page-open=cancelled");
            const retry = descendants(view).find(item => item instanceof LinkText && item.visible && item.references.links.length > 0
                && item.text === view.problem);
            verify(retry !== undefined);
            const target = retry.references.links[0];
            compare([target.page, target.tab], ["vgs.power", "Setup/wakeSources"]);
            retry.pageActivated(target.page, target.tab);
            compare(requests, [["vgs.power", "Setup/wakeSources"], ["vgs.power", "Setup/wakeSources"]]);
        }
        function test_field_height_in_both_surfaces_data() {
            return [
                { tag: "flyout", component: flyout },
                { tag: "section", component: section }
            ];
        }
        function test_field_height_in_both_surfaces(data) {
            const view = createTemporaryObject(data.component, root, { shell: shell(battery("discharging")) });
            verify(view !== null);
            verify(renderedFrame(view));
            const awake = descendants(view).find(item => item instanceof Power.StayAwake);
            verify(awake !== undefined);
            const select = awake.children.find(item => item instanceof Select);
            const start = awake.children.find(item => item instanceof Button);
            compare(select.height, Theme.textField.height);
            compare(start.height, select.height);
            if (awake.buttonBelow) {
                verify(start.y >= select.y + select.height);
                verify(start.x + start.width <= awake.availableWidth);
            } else compare(start.mapToItem(awake, 0, 0).y, select.y);
        }
        function test_battery_state_icon_data() {
            return [
                { tag: "absent", battery: { present: false, level: 0, charging: false, state: "absent", secondsToEmpty: 0, secondsToFull: 0 }, icon: "battery", tone: "textMuted" },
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
            const field = descendants(view).find(item => item instanceof Field);
            verify(field !== undefined && field.visible);
            const icons = descendants(field).filter(item => item instanceof Icon && item.visible);
            compare(icons.length, 1);
            compare(icons[0].name, data.icon);
            compare(icons[0].color, Qt.color(Theme.color[data.tone]));
            compare(icons[0].size, Theme.icon.size.sm);
            const text = icons[0].parent.children.find(item => item instanceof Label);
            verify(icons[0].x + icons[0].width < text.x);
            compare(icons[0].y, text.topForLeadingIcon(icons[0].height));
            if (data.battery.present) {
                const row = field.children.find(item => item instanceof FormRow);
                const key = displayedTextRenderer(semanticLabelItems(row)[0]);
                const level = field.control[0].children.find(item => item instanceof Label);
                const keyCentre = key.mapToItem(view, 0, (key.baselineOffset + key.capTop()) / 2).y;
                const levelCentre = level.mapToItem(view, 0, (level.baselineOffset + level.capTop()) / 2).y;
                verify(Math.abs(keyCentre - levelCentre) <= 1, "the battery key stays beside the first value line");
            }
        }
        function test_stay_awake_spacing() {
            const view = createTemporaryObject(flyout, root, { shell: shell(battery("charging")) });
            verify(view !== null);
            verify(renderedFrame(view));
            const all = descendants(view);
            const awake = all.find(item => item instanceof Power.StayAwake);
            const field = all.find(item => item instanceof Field && descendants(item).indexOf(awake) !== -1);
            const progress = all.find(item => item instanceof ProgressBar);
            const tiles = all.find(item => item instanceof TileGroup);
            const labels = semanticLabelItems(field);
            compare(labels.length, 1, "Stay awake draws one label above its control");
            const label = labels[0];
            compare(label.mapToItem(view, 0, 0).y - (progress.mapToItem(view, 0, 0).y + progress.height),
                Theme.stack.group + Theme.stack.row);
            compare(tiles.mapToItem(view, 0, 0).y - (field.mapToItem(view, 0, 0).y + field.height - field.bottomPadding),
                Theme.stack.group + Theme.space.md);
        }
    }
}
