import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// Spinner, ProgressBar, Badge and Kbd: the spinner turns only while the
// theme's duration is above zero, the bar's fill follows its position and
// slides while indeterminate, a bar's neutral tone draws the muted ink, a
// badge draws its tone and logs an unknown
// one, a badge's, a button's and a form row's drawn label ink sits on its
// box's centre at scale 1 and 2, a verbatim badge keeps its text's case on the same box, and a key cap sizes to its text
// and draws it in the kbd role.
Item {
    id: root
    width: 300
    height: 200

    Spinner { id: spinner; description: "Searching for screens" }
    ProgressBar { id: progress; value: 0.25; width: 200; y: 30 }
    ProgressBar { id: busy; indeterminate: true; width: 200; y: 50 }
    ProgressBar { id: mirroredBar; value: 0.25; width: 200; y: 60; LayoutMirroring.enabled: true }
    Badge { id: badge; text: "Verified"; tone: "success"; y: 70 }
    Badge { id: badgeIcon; text: "Verified"; tone: "success"; iconName: "check"; y: 100 }
    Badge { id: badgeMd; text: "Verified"; tone: "success"; size: "md"; y: 130 }
    Badge { id: badgeVerbatim; text: "voxtype-bin"; verbatim: true; x: 150; y: 70 }
    // The surface that holds the caps, whose ground their ink is solved on.
    Surface {
        y: 150
        width: 200
        height: 70
        Kbd { id: kbd; text: "Ctrl"; y: 10 }
        Kbd { id: key; text: "K"; y: 40; x: 100 }
    }
    Component {
        id: scaledWindow
        Window { width: 640; height: 240; color: "black" }
    }
    Component {
        id: gradientProgress
        ProgressBar {
            id: gradientBar
            width: 200
            value: 1
            readonly property color middle: Theme.inputMeter.good
            trackColor: Theme.inputMeter.track
            fillGradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.inputMeter.low }
                // Sound sends the shared converter a derived RGBA record.
                GradientStop { position: 0.5; color: Theme.toColor({ r: gradientBar.middle.r, g: gradientBar.middle.g, b: gradientBar.middle.b, a: 1 }) }
                GradientStop { position: 1; color: Theme.inputMeter.high }
            }
        }
    }

    UnitCase {
        name: "feedback"
        when: windowShown

        function init() { UnitTheme.reset(); kbd.value = false; }

        function fill(bar) { return bar.contentItem.children[0]; }
        function instrumentedSpinner() {
            const request = new XMLHttpRequest();
            request.open("GET", UnitPaths.UI_DIR + "/feedback/Spinner.qml", false);
            request.send();
            let source = request.responseText;
            verify(source.indexOf("Shape {") !== -1, "the spinner source has a Shape");
            verify(source.indexOf("RotationAnimation on rotation {") !== -1, "the spinner source has a rotation animation");
            source = source.replace("Shape {", "Shape { property alias spin: spin");
            source = source.replace("RotationAnimation on rotation {", "RotationAnimation on rotation { id: spin");
            return Qt.createQmlObject(source, root, "InstrumentedSpinner");
        }
        function badgeLabel(item) { return item.children.find(child => child.role === "tag"); }
        // The chip's icon, which its Loader builds only while it draws one.
        function badgeIconItem(item) {
            const slot = item.children.find(child => child.item !== undefined && child.item !== null && child.item.name === item.iconName);
            return slot === undefined ? undefined : slot.item;
        }
        function kbdLabel(item) { return item.children[0]; }

        function test_spinner_has_a_name_without_a_pointer_handler() {
            compare(spinner.Accessible.name, "Searching for screens");
            compare(spinner.Accessible.role, Accessible.ProgressBar);
            verify(!spinner.children.some(child => child instanceof Tooltip));
        }

        function test_spinner_turns_and_reduced_motion_stops_it() {
            const checked = instrumentedSpinner();
            compare(checked.width, Theme.spinner.size);
            const shape = checked.children[0];
            const spin = shape.spin;
            const angle = shape.rotation;
            tryVerify(() => shape.rotation !== angle, 1000, "the arc turned");
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            compare(Theme.spinner.duration, 0);
            compare(spin.running, false);
            checked.destroy();
        }

        function test_progress_fill_follows_the_value() {
            fuzzyCompare(fill(progress).width, progress.contentItem.width / 4, 1);
            compare(progress.height, Theme.progress.height);
            compare(String(fill(progress).color), String(Qt.color(Theme.progress.fill)));
            const slide = fill(busy).x;
            fuzzyCompare(fill(busy).width, busy.contentItem.width * Theme.progress.indeterminateShare, 1);
            tryVerify(() => fill(busy).x !== slide, 1000, "the indeterminate fill moved");
            // Leaving the indeterminate state returns the fill to the origin.
            busy.indeterminate = false;
            busy.value = 1;
            tryCompare(fill(busy), "x", 0);
            fuzzyCompare(fill(busy).width, busy.contentItem.width, 1);
            busy.indeterminate = true;
        }

        function test_mirrored_progress_fills_from_the_right() {
            fuzzyCompare(fill(mirroredBar).width, mirroredBar.contentItem.width / 4, 1);
            fuzzyCompare(fill(mirroredBar).x + fill(mirroredBar).width, mirroredBar.contentItem.width, 1);
            mirroredBar.value = 0;
            fuzzyCompare(fill(mirroredBar).width, 0, 1);
            mirroredBar.value = 0.25;
        }

        function test_progress_draws_its_gradient_data() {
            const rows = [];
            for (const theme of ["vgs", "catalog/flexoki-light"])
                for (const state of [
                    { name: "partial", value: 0.5 },
                    { name: "full", value: 1 },
                    { name: "mirrored partial", value: 0.5, mirrored: true },
                    { name: "mirrored full", value: 1, mirrored: true },
                    { name: "indeterminate", value: 1, indeterminate: true }
                ])
                    rows.push({ tag: theme + " " + state.name, theme: theme, state: state });
            return rows;
        }

        function pixelMatches(image, x, y, color) {
            return Math.abs(image.red(x, y) - color.r * 255) <= 6
                && Math.abs(image.green(x, y) - color.g * 255) <= 6
                && Math.abs(image.blue(x, y) - color.b * 255) <= 6
                && image.alpha(x, y) === 255;
        }

        // Read the shipped drawing, not a colour model: the complete filled
        // span keeps opaque track above and below it, even at full value.
        // Padding adds ground without reducing the original four-pixel ink.
        function test_progress_draws_its_gradient(data) {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../themes/" + data.theme + "/theme.json"), false);
            request.send();
            const tokens = JSON.parse(request.responseText).tokens;
            tokens.motion = { scale: 0 };
            compare(UnitTheme.override(tokens), "ok");
            // A separate opaque window keeps the other feedback fixtures
            // out of the grab and gives rounded edges the actual card ground.
            const window = createTemporaryObject(scaledWindow, null, { color: Theme.color.surfaceRaised, visible: true });
            const bar = createTemporaryObject(gradientProgress, window.contentItem, { x: 8, y: 8 });
            bar.value = data.state.value;
            bar.LayoutMirroring.enabled = data.state.mirrored === true;
            bar.indeterminate = data.state.indeterminate === true;
            const ink = fill(bar);
            compare(ink.height, Theme.progress.height, "the gradient keeps the default stroke thickness");
            const track = Qt.color(Theme.inputMeter.track);
            compare(bar.background.color, track);
            renderedFrame(bar);
            const image = grabImage(bar);
            const start = bar.contentItem.x + ink.x;
            const middleY = Math.floor(bar.height / 2);
            for (let x = Math.ceil(start + 6); x < start + ink.width - 6; x++) {
                verify(pixelMatches(image, x, 0, track), "track above filled pixel " + x);
                verify(pixelMatches(image, x, image.height - 1, track), "track below filled pixel " + x);
            }
            verify(bar.contentItem.x > 0, "ground before the full fill");
            verify(bar.contentItem.x + bar.contentItem.width < bar.width, "ground after the full fill");
            const green = Qt.color(Theme.inputMeter.good);
            verify(pixelMatches(image, Math.floor(start + ink.width / 2), middleY, green), "the gradient still draws its middle colour");
            if (!bar.indeterminate) {
                fuzzyCompare(ink.width, bar.contentItem.width * bar.position, 1);
                fuzzyCompare(ink.x, bar.mirrored ? bar.contentItem.width - ink.width : 0, 1);
            }
            bar.fillGradient = null;
            compare(bar.height, Theme.progress.height, "removing the gradient restores the ordinary height");
            compare(bar.contentItem.x, 0);
            compare(bar.contentItem.y, 0);
            compare(ink.height, bar.height);
        }

        // expected-log: ProgressBar: no tone named "loud"; drawing accent -- the test names an unknown tone on purpose
        function test_progress_draws_its_tone() {
            const bar = Qt.createQmlObject("import qs.Ui\nProgressBar { value: 0.5 }", root);
            compare(bar.tone, "accent");
            compare(String(fill(bar).color), String(Qt.color(Theme.progress.fill)));
            // A quantity at rest draws in the muted ink the bar shares with
            // a calm shield, whatever hue the theme's accent has.
            bar.tone = "neutral";
            compare(String(fill(bar).color), String(Qt.color(Theme.color.textMuted)), "neutral");
            for (const tone of ["info", "success", "warning", "danger"]) {
                bar.tone = tone;
                compare(String(fill(bar).color), String(Qt.color(Theme.badge.tone[tone].foreground)), tone);
            }
            bar.tone = "loud";
            compare(String(fill(bar).color), String(Qt.color(Theme.progress.fill)));
            bar.destroy();
        }

        // expected-log: Badge: no tone named "loud" -- the test names an unknown tone on purpose
        function test_badge_draws_its_tone() {
            compare(String(badge.color), String(Qt.color(Theme.badge.tone.success.background)));
            compare(badge.height, Theme.badge.size.sm.height);
            compare(badgeMd.height, Theme.badge.size.md.height);
            const odd = Qt.createQmlObject("import qs.Ui\nBadge { tone: \"loud\"; text: \"x\" }", root);
            compare(String(odd.color), String(Qt.color(Theme.badge.tone.neutral.background)));
            odd.destroy();
        }

        function test_badge_centres_text_and_uses_optical_width() {
            // The capital centre sits on the box centre on a whole-pixel
            // baseline: within half a pixel of it.
            const label = badgeLabel(badge);
            compare(label.y + label.baselineOffset, Math.round(label.y + label.baselineOffset), "a whole-pixel baseline");
            fuzzyCompare(label.y + label.capCentre, badge.height / 2, 0.5);
            fuzzyCompare(label.x, Theme.badge.size.sm.paddingX, 0.5);
            fuzzyCompare(badge.width - (label.x + label.opticalWidth), Theme.badge.size.sm.paddingX, 0.5);
            const icon = badgeIconItem(badgeIcon);
            const iconLabel = badgeLabel(badgeIcon);
            fuzzyCompare(icon.mapToItem(badgeIcon, 0, 0).y + icon.height / 2, badgeIcon.height / 2, 1);
            compare(iconLabel.y + iconLabel.baselineOffset, Math.round(iconLabel.y + iconLabel.baselineOffset), "a whole-pixel baseline");
            fuzzyCompare(iconLabel.y + iconLabel.capCentre, badgeIcon.height / 2, 0.5);
            fuzzyCompare(badgeIcon.width, 2 * Theme.badge.size.sm.paddingX + icon.width + Theme.badge.gap + iconLabel.opticalWidth, 0.5);
        }

        // The drawn label's ink box against its box, in device pixels: the
        // offset of the ink box's centre from the box's centre. `img` holds
        // the window's device pixels and `ratio` device pixels a pixel; `at`
        // is the box's top left in the window and `inset` the pixels kept
        // clear on each side, the corner radius or a border. A pixel is ink
        // by its colour distance from the box's fill, as a share of the
        // strongest ink pixel, and a partly inked edge pixel counts by that
        // share.
        function inkOffset(img, ratio, at, width, height, insetX, insetY) {
            const centreX = (at.x + width / 2) * ratio;
            const centreY = (at.y + height / 2) * ratio;
            const x0 = Math.ceil((at.x + insetX) * ratio) + 1;
            const x1 = Math.floor((at.x + width - insetX) * ratio) - 1;
            const y0 = Math.ceil((at.y + insetY) * ratio) + 1;
            const y1 = Math.floor((at.y + height - insetY) * ratio) - 1;
            const fx = x0, fy = y0;
            const distance = (x, y) => Math.abs(img.red(x, y) - img.red(fx, fy)) + Math.abs(img.green(x, y) - img.green(fx, fy)) + Math.abs(img.blue(x, y) - img.blue(fx, fy));
            let strongest = 0;
            for (let x = x0; x < x1; x++)
                for (let y = y0; y < y1; y++)
                    strongest = Math.max(strongest, distance(x, y));
            const columns = {}, rows = {};
            for (let x = x0; x < x1; x++)
                for (let y = y0; y < y1; y++) {
                    const share = distance(x, y) / strongest;
                    columns[x] = Math.max(columns[x] || 0, share);
                    rows[y] = Math.max(rows[y] || 0, share);
                }
            const inked = table => Object.keys(table).map(Number).filter(key => table[key] > 0.1).sort((a, b) => a - b);
            const xs = inked(columns), ys = inked(rows);
            verify(xs.length > 0 && ys.length > 0, "the box draws ink");
            const left = xs[0] + 1 - columns[xs[0]], right = xs[xs.length - 1] + columns[xs[xs.length - 1]];
            const top = ys[0] + 1 - rows[ys[0]], bottom = ys[ys.length - 1] + rows[ys[ys.length - 1]];
            return { x: (left + right) / 2 - centreX, y: (top + bottom) / 2 - centreY };
        }

        // A Badge, a Button and a FormRow label draw their ink within half
        // a device pixel of their box's centre at scale 1 and at scale 2, a
        // badge and a button on both axes and a row's start-aligned label
        // on the vertical one; a whole device pixel baseline cannot do
        // better for an odd ink height in an even box. The window opens on
        // the offscreen screen of the row's scale (scripts/qml-unit.sh). The
        // shifted rows are the check's must-fail controls: a label moved a
        // device pixel left, or a device pixel up, is off centre, and at
        // scale 2 that is the half pixel a whole-pixel baseline leaves.
        function test_label_ink_centred_data() {
            const rows = [];
            for (const scale of [1, 2]) {
                const at = " at " + scale + "x";
                for (const size of ["sm", "md"]) {
                    rows.push({ tag: "badge one digit " + size + at, kind: "badge", text: "1", size: size, scale: scale });
                    rows.push({ tag: "badge other digit " + size + at, kind: "badge", text: "2", size: size, scale: scale });
                    rows.push({ tag: "badge two digits " + size + at, kind: "badge", text: "12", size: size, scale: scale });
                    rows.push({ tag: "badge text " + size + at, kind: "badge", text: "Set on", size: size, scale: scale });
                    rows.push({ tag: "button " + size + at, kind: "button", text: "Set on", size: size, scale: scale });
                }
                rows.push({ tag: "row label" + at, kind: "row", text: "Set on", scale: scale });
                rows.push({ tag: "control: badge a device pixel left" + at, kind: "badge", text: "2", size: "md", scale: scale, shiftX: -1, centred: false });
                rows.push({ tag: "control: badge a device pixel up" + at, kind: "badge", text: "2", size: "md", scale: scale, shiftY: -1, centred: false });
                rows.push({ tag: "control: button a device pixel up" + at, kind: "button", text: "Set on", size: "md", scale: scale, shiftY: -1, centred: false });
                rows.push({ tag: "control: row label a device pixel up" + at, kind: "row", text: "Set on", scale: scale, shiftY: -1, centred: false });
            }
            return rows;
        }

        function test_label_ink_centred(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const window = scaledWindow.createObject(null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            window.visible = true;
            const made = {
                badge: () => Qt.createQmlObject("import qs.Ui\nBadge { tone: \"accent\" }", window.contentItem),
                button: () => Qt.createQmlObject("import qs.Ui\nButton {}", window.contentItem),
                row: () => Qt.createQmlObject("import qs.Ui\nFormRow { width: 300 }", window.contentItem)
            }[data.kind]();
            made.x = 8;
            made.y = 8;
            if (data.kind === "row") {
                made.label = data.text;
            } else {
                made.text = data.text;
                made.size = data.size;
            }
            const label = data.kind === "badge" ? badgeLabel(made) : data.kind === "button" ? made.contentItem.children.find(child => child.role === "button") : displayedTextRenderer(semanticLabelItems(made)[0]);
            const ratio = label.Screen.devicePixelRatio;
            compare(ratio, data.scale, "the window draws at its screen's scale");
            // A button's label is anchored, so the controls move the drawn
            // label rather than its position.
            label.transform = Qt.createQmlObject("import QtQuick\nTranslate {}", label);
            label.transform[0].x = (data.shiftX || 0) / ratio;
            label.transform[0].y = (data.shiftY || 0) / ratio;
            renderedFrame(window.contentItem);
            // The grab of a scaled window's content item holds its device
            // pixels from the top left, as many as the item's size in
            // pixels: qmltestrunner 6.11.2, read in a run. The window is
            // twice as large as the box needs.
            const img = grabImage(window.contentItem);
            const at = made.mapToItem(window.contentItem, 0, 0);
            const box = data.kind === "row" ? { x: label.x, width: label.width, height: made.boxHeight, insetX: 0, insetY: 0 }
                : data.kind === "button" ? { x: 0, width: made.width, height: made.height, insetX: Theme.button.radius + Theme.button.border, insetY: Theme.button.border }
                : { x: 0, width: made.width, height: made.height, insetX: made.radius, insetY: 0 };
            verify((at.x + box.x + box.width) * ratio <= img.width && (at.y + box.height) * ratio <= img.height, "the box lies in the grab");
            const offset = inkOffset(img, ratio, Qt.point(at.x + box.x, at.y), box.width, box.height, box.insetX, box.insetY);
            window.destroy();
            // Half a device pixel, and the digits' overshoot past the capitals.
            const centred = (data.kind === "row" || Math.abs(offset.x) <= 0.6) && Math.abs(offset.y) <= 0.6;
            compare(centred, data.centred !== false, "ink offset in device pixels x " + offset.x + " y " + offset.y);
        }

        // A package name keeps its case: both draw the text as written,
        // a verbatim one in the fixed-width face, on the same height with its
        // capital centre on the box centre.
        function test_badge_verbatim_keeps_case() {
            const plain = badge.children.find(child => child.text === badge.text);
            const label = badgeVerbatim.children.find(child => child.text === badgeVerbatim.text);
            compare(plain.font.capitalization, Font.MixedCase, "a default badge keeps the case");
            verify(plain.font.family !== label.font.family, "a verbatim badge draws in the fixed-width face");
            compare(label.font.capitalization, Font.MixedCase, "a verbatim badge keeps the case");
            compare(label.text, "voxtype-bin");
            compare(badgeVerbatim.height, Theme.badge.size.sm.height);
            compare(label.y + label.baselineOffset, Math.round(label.y + label.baselineOffset), "a whole-pixel baseline");
            fuzzyCompare(label.y + label.capCentre, badgeVerbatim.height / 2, 0.5);
            fuzzyCompare(badgeVerbatim.width - (label.x + label.opticalWidth), Theme.badge.size.sm.paddingX, 0.5);
        }

        function test_kbd_sizes_to_its_text() {
            verify(kbd.width > 2 * Theme.kbd.paddingX, "the cap is wider than its padding");
            compare(kbd.border.width, Theme.kbd.border);
            const label = kbdLabel(kbd);
            compare(kbd.height, Theme.kbd.height);
            compare(kbd.height, 20);
            verify(kbd.width >= kbd.height, "the cap is never narrower than it is tall");
            compare(key.width, key.height, "a one-letter cap is square");
            fuzzyCompare(kbdLabel(key).x + kbdLabel(key).opticalWidth / 2, key.width / 2, 0.5);
            compare(kbd.width, Math.round(kbd.width));
            fuzzyCompare(label.x, Theme.kbd.paddingX, 0.5);
            fuzzyCompare(kbd.width - (label.x + label.opticalWidth), Theme.kbd.paddingX, 0.5);
            fuzzyCompare(label.y + label.capCentre, kbd.height / 2, 0.5);
            compare(UnitTheme.override({ kbd: { paddingX: 12, height: 24, background: "#00ff00" } }), "ok");
            compare(String(kbd.color), "#00ff00");
            verify(kbd.width > 24, "wider padding widens the cap");
            compare(kbd.height, 24);
        }

        function test_kbd_draws_its_part_data() {
            return [
                { tag: "hint key name", value: false, role: "keyName", ink: () => Theme.kbd.foreground },
                { tag: "field value", value: true, role: "kbd", ink: () => Theme.color.text }
            ];
        }

        // A hint's key name draws small and muted; a field's bound key is
        // the field's value and draws in the chrome size and body ink.
        function test_kbd_draws_its_part(data) {
            kbd.value = data.value;
            const label = kbd.children[0];
            compare(label.role, data.role);
            compare(label.font.pixelSize, Theme.text[data.role].size);
            compare(label.font.weight, Theme.text[data.role].weight);
            compare(label.lineHeight, label.lineBox);
            compare(label.color, Qt.color(data.ink()));
        }
    }
}
