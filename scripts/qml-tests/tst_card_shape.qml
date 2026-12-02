import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.notifications" as Notifications
import "../../shell/plugins/vgs.notifications/Appearance.js" as NotificationLook
import "../../shell/plugins/vgs.launcher" as LauncherPlugin
import "../../shell/plugins/vgs.ui" as UiPlugin

// Rounded or Square for the notification and launcher cards (Settings >
// Appearance > UI, `cardShape`). Square draws every notification card and
// the launcher card with square corners, glass on or off; Rounded, the
// unset default, draws today's shapes: a notification card is a pill at
// every height, half its height round, with glass on, and the raised
// surface's own corner with glass off, and the launcher card 35 round.
Item {
    id: root
    width: 900
    height: 700

    readonly property var look: Theme.appearance(NotificationLook.TOKENS, NotificationLook.LIGHT)
    // The text column the card's corner leaves, read at the base revision
    // under the full radius: 20 from a 14 px pad on a 420 x 94 card with a
    // 4 px clearance. Square leaves the pad alone.
    readonly property real roundedColumn: 20

    Component {
        id: faceComponent
        Notifications.CardFace {
            key: ""
            look: root.look
            textColumn: root.look.card.pad
            width: root.look.card.width
        }
    }
    Component {
        id: scrollComponent
        Notifications.CardScroll { look: root.look; width: root.look.card.width; height: root.look.card.maxHeight }
    }
    Component {
        id: launcherComponent
        LauncherPlugin.Launcher { anchors.fill: parent }
    }

    // A stand-in `appearance` capability that records each write.
    QtObject {
        id: capability
        property var values: ({})
        property var writes: []
        readonly property var sources: ({ controlRadius: values.controlRadius === undefined ? "theme" : "user", cardShape: values.cardShape === undefined ? "rounded" : "user" })
        readonly property var theme: ({ controlRadius: 0 })
        readonly property var keys: ({ controlRadius: { min: 0, max: 16 } })
        function set(key, value) {
            writes = writes.concat([[key, value]]);
            const next = Object.assign({}, values);
            next[key] = value;
            values = next;
            return "ok";
        }
        function unset(key) { return "ok"; }
    }
    Component {
        id: paneComponent
        UiPlugin.Pane { width: 600; shell: ({ appearance: capability }) }
    }

    UnitCase {
        name: "card shape"
        when: windowShown

        function init() { Theme.appearanceInput = ""; UnitTheme.reset(); }
        function cleanup() { Theme.appearanceInput = ""; UnitTheme.reset(); capability.values = {}; capability.writes = []; }

        function glassOf(item) {
            if (item.glassSurface === true) return item;
            for (const child of item.children) {
                const found = glassOf(child);
                if (found !== null) return found;
            }
            return null;
        }
        function textsOf(item, out) {
            if (typeof item.text === "string" && item.visible) out.push(item.text);
            for (const child of item.children) textsOf(child, out);
            return out;
        }
        function selectIn(item) {
            if (item.textRole === "label" && item.currentText !== undefined) return item;
            for (const child of item.children) {
                const found = selectIn(child);
                if (found !== null) return found;
            }
            return null;
        }

        readonly property var bodies: [
            ["one line", ""],
            ["two lines", "Synced 14 files in Notes."],
            ["three lines", "Synced 14 files in Notes.\n2 files wait for a free space on the drive."],
            ["tallest", "tallest"]
        ]

        function test_a_notification_card_takes_the_shape_data() {
            const rows = [];
            for (const shape of ["unset", "rounded", "square"])
                for (const glass of ["on", "off"])
                    for (const [lines, body] of bodies)
                        rows.push({ tag: shape + " glass " + glass + " " + lines, shape: shape, glass: glass, body: body });
            return rows;
        }
        // A UI corner of 8 rounds the raised surface 16, so a card without
        // glass shows whether it keeps that corner or squares it.
        function test_a_notification_card_takes_the_shape(data) {
            const user = { glassSurfaces: { notifications: data.glass }, controlRadius: 8 };
            if (data.shape !== "unset") user.cardShape = data.shape;
            Theme.appearanceInput = JSON.stringify(user);
            const face = createTemporaryObject(faceComponent, root, { summary: "Google Drive", body: data.body === "tallest" ? "" : data.body });
            face.height = data.body === "tallest" ? root.look.card.maxHeight : face.implicitHeight;
            const glass = glassOf(face);
            verify(glass !== null, "the card draws its glass");
            compare(glass.on, data.glass === "on", "the card follows its Glass page row");
            tryVerify(() => face.height > 0 && glass.height === face.height, 1000, "the glass follows the card");
            const square = data.shape === "square";
            compare(face.card.radius, square ? 0 : Theme.radius.full, "the card's corner");
            if (data.glass === "on")
                compare(glass.corner, square ? 0 : face.height / 2, "a glass card is a pill under Rounded, half its height round");
            else
                compare(glass.corner, square ? 0 : Theme.surface.radius, "a card without glass takes the raised surface's corner under Rounded");
        }

        function test_the_text_column_clears_the_corner_it_draws_data() {
            return [{ tag: "unset", user: {}, column: root.roundedColumn }, { tag: "rounded", user: { cardShape: "rounded" }, column: root.roundedColumn },
                { tag: "square", user: { cardShape: "square" }, column: root.look.card.pad }];
        }
        function test_the_text_column_clears_the_corner_it_draws(data) {
            Theme.appearanceInput = JSON.stringify(data.user);
            const scroll = createTemporaryObject(scrollComponent, root);
            compare(scroll.textColumn, data.column);
        }

        function test_the_launcher_card_takes_the_shape_data() {
            const rows = [];
            for (const [shape, corner] of [["unset", 35], ["rounded", 35], ["square", 0]])
                for (const glass of ["on", "off"])
                    rows.push({ tag: shape + " glass " + glass, shape: shape, glass: glass, corner: corner });
            return rows;
        }
        function test_the_launcher_card_takes_the_shape(data) {
            const user = { glassSurfaces: { launcher: data.glass }, controlRadius: 8 };
            if (data.shape !== "unset") user.cardShape = data.shape;
            Theme.appearanceInput = JSON.stringify(user);
            const launcher = createTemporaryObject(launcherComponent, root);
            const card = glassOf(launcher);
            verify(card !== null, "the launcher draws its card");
            compare(card.on, data.glass === "on", "the card follows its Glass page row");
            compare(launcher.look.card.radius, data.corner, "the card's corner");
            if (data.glass === "off")
                compare(card.corner, Math.min(Theme.surface.radius, data.corner), "without glass, the raised surface's corner, no rounder than the shape");
        }

        // The row shows Rounded while nothing is stored, and writes the
        // member the judge reads (ThemeLogic.APPEARANCE.cardShape).
        function test_the_row_writes_the_shape_with_rounded_unset() {
            const pane = createTemporaryObject(paneComponent, root);
            const select = selectIn(pane);
            verify(select !== null, "the pane holds the shape row");
            compare(select.currentText, "Rounded", "nothing stored shows Rounded");
            select.choose(1);
            compare(capability.writes, [["cardShape", "square"]]);
            compare(select.currentText, "Square");
            select.choose(0);
            compare(capability.writes, [["cardShape", "square"], ["cardShape", "rounded"]]);
        }

        // The corner row shows no pixel number, on its slider or its message.
        function test_the_corner_row_shows_no_pixel_number() {
            capability.values = { controlRadius: 8 };
            const pane = createTemporaryObject(paneComponent, root);
            const shown = textsOf(pane, []);
            verify(shown.some(text => text.indexOf("square corners") !== -1), "the message names the theme's corners: " + JSON.stringify(shown));
            verify(!shown.some(text => /\d\s*px/.test(text)), "no text shows a pixel number: " + JSON.stringify(shown));
        }
    }
}
