#!/usr/bin/env node
// The browsers' decisions, shell/plugins/vgs.themes/BrowserLogic.js, and
// the plugin's file URLs, Files.js, under node: the payload and its views;
// the theme view's cards merged from the list, the catalog and the images,
// the filter, the selection, the download offer, whether an apply ends
// in it and whether an apply closes on the publish; the wallpaper view's sources, scopes, cards,
// download or update card, keys, selection and the name under its rail; the lines the browsers show
// and the service's apply notice. Every expected value is written out by
// hand, Qt's key codes from qnamespace.h.
//
// The controls at the end edit a copy of the logic, one rule at a time,
// and require this suite to fail on each copy.
// loads: shell/plugins/vgs.themes/* -- the cases read the plugin views they list
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const { load } = require("../bin/lib/qml-library.js");

const dir = path.join(__dirname, "..", "shell", "plugins", "vgs.themes");
const file = path.join(dir, "BrowserLogic.js");
// The logic runs in its own context, whose arrays and objects are not this
// one's; values are compared as JSON.
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message === undefined ? JSON.stringify(want) : message);

const PALETTE = { background: "#101010ff", foreground: "#eeeeeeff", accent: "#3366ffff" };
const pkg = (name, source, state) => ({ name, displayName: null, source, state, reason: state === "refused" ? "unknown-token" : null, palette: state === "refused" ? null : PALETTE });
const pin = size => ({ repo: "https://github.com/vanillagreencom/vgs-themes", release: "themes", archive: "a.tar.gz", size, sha256: "a".repeat(64) });
const TERMINAL = Object.fromEntries(Array.from({ length: 16 }, (_, index) => ["color" + index, "#000000ff"]));
const entry = (name, installed, imagery, imageryInstalled) => ({ name, mode: "dark", previewPath: name === "akane" ? "/c/akane/preview.jpg" : null, palette: PALETTE, tokens: { palette: PALETTE }, terminal: TERMINAL, imagery, installed, imageryInstalled, imageryUpdate: false, definitionUpdate: false });

// Payloads refused: [label, text, error].
const PAYLOAD_REFUSED = [
    ["not JSON", "nope", "payload=not-json"],
    ["a list", "[]", "payload=not-object"],
    ["null", "null", "payload=not-object"],
    ["an unknown key", JSON.stringify({ view: "themes", source: "x" }), "payload=unknown-key key=source"],
    ["an unknown view", JSON.stringify({ view: "fonts" }), "payload=view got=\"fonts\""],
    ["a view that is no string", JSON.stringify({ view: 1 }), "payload=view got=1"]
];

// Filter edits: [label, text, edit, result].
const EDITS = [
    ["a character appends", "no", { kind: "type", text: "r" }, "nor"],
    ["a space appends", "arc", { kind: "type", text: " " }, "arc "],
    ["erase drops one character", "nord", { kind: "erase" }, "nor"],
    ["erase on nothing is nothing", "", { kind: "erase" }, ""],
    ["a word erase drops the last word and its spaces", "arc blue  ", { kind: "eraseWord" }, "arc "],
    ["clear drops everything", "arc blue", { kind: "clear" }, ""]
];

function verify(logic, files) {
    // Producer diagnostics never cross the display boundary.
    for (const diagnostic of ["busy", "start-failed", "output-unreadable", "sha256", "fetch=download", "unwritable", "wiring-conflict", "not-detected", "missing", "malformed-schema", "unexpected: key=value"]) {
        const text = logic.reasonText(diagnostic);
        assert.ok(text.length > 0, "a failed operation must tell the user");
        assert.doesNotMatch(text, /[a-z][a-z-]*=|start-failed|output-unreadable/, "diagnostic fields stay in logs");
    }
    // theme-download refuses insecure URLs; the core TUI judge refuses a missing launcher.
    for (const diagnostic of [
        "not-https",
        "redirect-not-https",
        "refused: tui=core/theme-add reason=launcher-missing"
    ]) {
        const text = logic.reasonText(diagnostic);
        assert.doesNotMatch(text, /[a-z][a-z-]*=|not-https|launcher-missing/, "diagnostic fields stay in logs");
    }
    // REASON_TEXT takes the first matching row, and the generic download and
    // missing rows also match these codes: each keeps its own category.
    for (const diagnostic of ["not-https", "redirect-not-https"])
        assert.notEqual(logic.reasonText(diagnostic), logic.reasonText("fetch=download"), diagnostic + " is not a connection failure");
    const launcherMissing = logic.reasonText("refused: tui=core/theme-add reason=launcher-missing");
    assert.notEqual(launcherMissing, logic.reasonText("missing"), "a missing terminal is not a missing theme");
    assert.notEqual(launcherMissing, logic.reasonText("unexpected: key=value"), "a missing terminal names its repair");
    assert.match(logic.reasonText("unexpected: key=value"), /could not tell why.*Try again/);
    assert.match(logic.reasonText("output-unreadable"), /could not read the result.*check/i);
    assert.match(logic.listProblem("output-unreadable"), /result.*reopen/i);
    assert.match(logic.listProblem("start-failed"), /start.*reopen/i);
    assert.match(logic.listProblem("unreadable"), /read.*reopen/i);
    assert.match(logic.appProblem("unreadable"), /app.*settings.*apply/i);
    assert.match(logic.appProblem("placeholder"), /template.*update/i);
    assert.match(logic.appProblem("reload-timeout"), /too long.*reopen/i);
    assert.match(logic.appProblem("reload-refused"), /refused.*reopen/i);
    assert.match(logic.appProblem("reload-failed"), /reload.*reopen/i);
    assert.match(logic.appProblem("smoke-reason"), /could not tell why.*apply/i);
    assert.match(logic.wallpaperProblem("no-image"), /no images.*wallpaper/i);
    assert.match(logic.wallpaperProblem("oversize"), /too large.*wallpaper/i);
    assert.match(logic.wallpaperProblem("no-backgrounds"), /no wallpapers.*choose/i);
    assert.match(logic.wallpaperProblem("not-applied"), /apply a theme.*try again/i);
    assert.match(logic.wallpaperProblem("malformed-screen"), /screen.*choose/i);
    assert.match(logic.wallpaperProblem("unreadable"), /wallpaper.*try again/i);
    assert.match(logic.wallpaperProblem("unknown"), /could not tell why.*wallpaper/i);
    assert.match(logic.problem("install", "nord", { state: "failed", reason: "exists" }, []), /already exists.*choose/i);
    assert.match(logic.problem("apply", "nord", { state: "partial", reason: null }, []), /Themes panel.*apply.*again/i);
    assert.match(logic.applyNotice("nord", { state: "partial", reason: null }, []).message, /Themes panel.*apply.*again/i);

    // Views and payloads.
    same(logic.VIEWS.map(v => [v.name, v.label, v.source]), [["themes", "Themes", "ThemeView.qml"], ["wallpapers", "Wallpapers", "WallpaperView.qml"]]);
    assert.equal(logic.viewSource("themes"), "ThemeView.qml");
    assert.equal(logic.viewSource("wallpapers"), "WallpaperView.qml");
    same(logic.parsePayload(JSON.stringify({ view: "wallpapers" })), { view: "wallpapers" });
    assert.throws(() => logic.viewSource("fonts"), /view="fonts" unknown/);
    for (const view of logic.VIEWS) assert.ok(fs.existsSync(path.join(dir, view.source)), "view " + view.name + " names a file beside Browser.qml");
    for (const qml of ["ThemeView.qml", "WallpaperView.qml"]) {
        const text = fs.readFileSync(path.join(dir, qml), "utf8");
        assert.equal(/view\.(listReason|catalogReason|imagesReason)/.test(text), false, qml + " reads status fields from root, not the captured refresh view");
    }
    const themeQml = fs.readFileSync(path.join(dir, "ThemeView.qml"), "utf8");
    assert.ok(themeQml.includes("onActiveFocusChanged: if (activeFocus) Qt.callLater(root.focusRail)"), "ThemeView tab clicks return focus to the carousel");
    const wallpaperQml = fs.readFileSync(path.join(dir, "WallpaperView.qml"), "utf8");
    assert.ok(wallpaperQml.includes("onActiveFocusChanged: if (activeFocus) Qt.callLater(root.takeKeys)"), "WallpaperView tab clicks return focus to the keyboard owner");
    same(logic.parsePayload("{}"), { view: "themes" }, "an empty payload opens the first view");
    same(logic.parsePayload(""), { view: "themes" }, "no payload opens the first view");
    same(logic.parsePayload(JSON.stringify({ view: "themes" })), { view: "themes" });
    for (const [label, text, error] of PAYLOAD_REFUSED)
        assert.throws(() => logic.parsePayload(text), e => e.message === error, label);

    assert.equal(logic.label("arc-blueberry", null), "Arc Blueberry");
    assert.equal(logic.label("tokyo_night", []), "Tokyo Night");

    // Cards: every source, one per name, in name order.
    const packages = [
        Object.assign(pkg("vgs", "shipped", "ok"), { displayName: "VGS", previewPath: "/themes/vgs/preview.jpg", tokens: { palette: PALETTE }, terminal: TERMINAL }),
        pkg("dusk", "shipped", "shadowed"),
        pkg("dusk", "installed", "ok"),
        pkg("nord", "installed", "ok"),
        pkg("broken", "installed", "refused"),
        pkg("mine", "installed", "ok")
    ];
    const entries = [
        entry("nord", true, pin(41617647), false),
        entry("akane", false, pin(2000000), false),
        entry("plain", false, null, false),
        entry("mine", false, pin(5), false)
    ];
    const images = [
        { background: "a.jpg", theme: "nord", path: "/t/nord/backgrounds/a.jpg" },
        { background: "b.jpg", theme: "nord", path: "/t/nord/backgrounds/b.jpg" },
        { background: "u.jpg", theme: null, path: "/u/u.jpg" }
    ];
    const built = logic.cards(packages, entries, images, "nord");
    same(built.map(c => [c.name, c.source, c.state, c.installed, c.image, c.imagery, c.displayed]), [
        ["akane", "catalog", "ok", false, null, { size: 2000000, installed: false }, false],
        ["broken", "installed", "refused", true, null, null, false],
        ["dusk", "installed", "ok", true, null, null, false],
        ["mine", "installed", "ok", true, null, null, false],
        ["nord", "installed", "ok", true, "/t/nord/backgrounds/a.jpg", { size: 41617647, installed: false }, true],
        ["plain", "catalog", "ok", false, null, null, false],
        ["vgs", "shipped", "ok", true, null, null, false]
    ]);
    // A stated display name titles its package wherever the browser names it.
    same(built.map(c => c.label), ["Akane", "Broken", "Dusk", "Mine", "Nord", "Plain", "VGS"]);
    assert.equal(logic.label("vgs", packages), "VGS");
    assert.equal(logic.label("vgs", [pkg("vgs", "shipped", "ok")]), "Vgs", "a package that states no display name keeps its title-cased name");
    assert.equal(logic.wallpaperEmpty(true, "theme", "vgs", [], "", packages).text, "VGS has no wallpapers");
    assert.equal(logic.wallpaperEmpty(true, "theme", "nord", [], "", packages).text, "Nord has no wallpapers");
    assert.equal(logic.problem("apply", "vgs", { state: "failed", reason: "busy" }, packages), "Could not apply VGS. VGS is still changing a theme. Wait until it is finished.");
    assert.equal(logic.applyNotice("vgs", { state: "failed", reason: "busy" }, packages).title, "Could not apply VGS");
    same(built.find(c => c.name === "akane").palette, PALETTE, "a catalog card carries the index palette");
    assert.equal(built.find(c => c.name === "akane").previewImage, "/c/akane/preview.jpg", "a catalog card carries its package preview");
    assert.equal(built.find(c => c.name === "vgs").previewImage, "/themes/vgs/preview.jpg", "an installed or shipped package preview wins");
    same(built.find(c => c.name === "akane").tokens, { palette: PALETTE }, "a catalog card carries the package tokens");
    same(built.find(c => c.name === "akane").terminal, TERMINAL, "a catalog card carries the terminal palette");
    same(built.find(c => c.name === "broken").reason, "unknown-token");
    // A catalog install with no image of its own leaves the wallpaper unset.
    same(logic.cards([pkg("nord", "installed", "ok")], [entry("nord", true, pin(9), true)], [], "vgs")[0].image, null);
    // The catalog or the image list failing leaves the listed packages.
    same(logic.cards(packages, null, null, "vgs").map(c => [c.name, c.image]), [["broken", null], ["dusk", null], ["mine", null], ["nord", null], ["vgs", null]]);
    same(logic.cards([], [], [], "vgs"), []);

    // Filter: one list holds every theme, installed or not.
    assert.equal(logic.matches(built[0], ""), true);
    assert.equal(logic.matches({ name: "arc-blueberry", label: "Arc Blueberry" }, "c b"), true, "the label matches with a space");
    assert.equal(logic.matches({ name: "arc-blueberry", label: "Arc Blueberry" }, "C-B"), true, "the name matches in any case");
    assert.equal(logic.matches({ name: "arc-blueberry", label: "Arc Blueberry" }, "nord"), false);
    same(logic.shown(built, "").map(c => c.name), ["akane", "broken", "dusk", "mine", "nord", "plain", "vgs"], "an empty filter shows every card");
    assert.ok(built.some(c => !c.installed) && built.some(c => c.installed), "the cards hold installed and catalog themes");
    same(logic.shown(built, "n").map(c => c.name), ["akane", "broken", "mine", "nord", "plain"], "the filter keeps the order and the catalog cards");
    same(logic.shown(built, "No").map(c => c.name), ["nord"]);
    const nordCard = built.find(c => c.name === "nord");
    assert.equal(logic.cardKey(nordCard), logic.cardKey(Object.assign({}, nordCard, { displayed: false, imagery: null })), "state the card does not draw keeps its key");
    for (const [label, change] of [
        ["a palette", { palette: Object.assign({}, PALETTE, { accent: "#ff0000ff" }) }],
        ["a package preview", { previewImage: "/t/nord/preview.jpg" }],
        ["tokens", { tokens: { palette: Object.assign({}, PALETTE, { accent: "#ff0000ff" }) } }],
        ["terminal slots", { terminal: Object.assign({}, TERMINAL, { color1: "#ff0000ff" }) }],
        ["a label", { label: "Nord Two" }],
        ["a name", { name: "nord-two" }]
    ]) assert.notEqual(logic.cardKey(Object.assign({}, nordCard, change)), logic.cardKey(nordCard), label + " changes the key");
    // A card's sixteen colours: its terminal slots color0 to color15 in
    // slot order, each made opaque; none while a slot is missing.
    const slots = { color10: "#00000a80", color0: "#00000000", color1: "#00000111", color2: "#000002ff", color3: "#000003ff", color4: "#000004ff", color5: "#000005ff", color6: "#000006ff", color7: "#000007ff", color8: "#000008ff", color9: "#000009ff", color11: "#00000bff", color12: "#00000cff", color13: "#00000dff", color14: "#00000eff", color15: "#00000fff" };
    same(logic.swatches(slots), ["#000000ff", "#000001ff", "#000002ff", "#000003ff", "#000004ff", "#000005ff", "#000006ff", "#000007ff", "#000008ff", "#000009ff", "#00000aff", "#00000bff", "#00000cff", "#00000dff", "#00000eff", "#00000fff"]);
    for (const [label, terminal] of [
        ["no terminal", null],
        ["a terminal without color15", Object.fromEntries(Object.entries(slots).filter(([key]) => key !== "color15"))]
    ]) assert.equal(logic.swatches(terminal), null, label + " gives no swatches");
    assert.equal(logic.railKey("/t/a.jpg", 7), logic.railKey("/t/a.jpg", 7), "one key in one generation is one card");
    assert.notEqual(logic.railKey("/t/a.jpg", 8), logic.railKey("/t/a.jpg", 7), "a new generation rebuilds the card");
    assert.notEqual(logic.railKey("/t/b.jpg", 7), logic.railKey("/t/a.jpg", 7), "another key is another card");
    // A plate 48 high holds a line whose capitals run from 4 to 15 under
    // its top: the ink's centre, 9.5, sits on the plate's, 24, from 15,
    // rounded up from 14.5; the line box's centre would put it at 12.
    assert.equal(logic.inkCentredTop(48, 4, 15), 15, "a plate centres its line by the ink");
    assert.equal(logic.inkCentredTop(72, 4, 39), 15, "a wrapped line's ink ends at its last baseline");
    assert.equal(logic.selection(built, "nord"), 4);
    assert.equal(logic.selection(built, "gone"), 0);
    assert.equal(logic.selection([], "nord"), 0);

    for (const [label, text, edit, result] of EDITS) assert.equal(logic.editFilter(text, edit), result, label);
    assert.throws(() => logic.editFilter("a", { kind: "type", text: "\n" }), /filter-edit=type/);
    assert.throws(() => logic.editFilter("a", { kind: "yank" }), /filter-edit="yank"/);
    for (const [text, want] of [["a", true], [" ", true], ["é", true], ["", false], ["ab", false], ["\t", false], ["\u007f", false], [undefined, false]])
        assert.equal(logic.typable(text), want, "typable " + JSON.stringify(text));

    // The offer: installed, displayed, pinned with bytes, not unpacked.
    const nord = built.find(c => c.name === "nord");
    assert.equal(logic.downloadOffer(nord), true);
    for (const [label, change] of [
        ["not displayed", { displayed: false }],
        ["not installed", { installed: false }],
        ["no pin", { imagery: null }],
        ["unpacked", { imagery: { size: 41617647, installed: true } }],
        ["an empty archive", { imagery: { size: 0, installed: false } }]
    ]) assert.equal(logic.downloadOffer(Object.assign({}, nord, change)), false, label);
    assert.equal(logic.downloadOffer(null), false);

    // The view's apply on the publish: close at once, or wait for the answer.
    const offered = Object.assign({}, nord, { installed: true, displayed: true });
    const plain = Object.assign({}, offered, { imagery: null });
    for (const [label, downloaded, card, want] of [
        ["an apply offers the wallpapers it can download", false, offered, true],
        ["an apply after the download offers nothing", true, offered, false],
        ["an apply with nothing to download offers nothing", false, plain, false],
        ["an apply with no card offers nothing", false, null, false]
    ]) assert.equal(logic.offersAfterApply(downloaded, card), want, label);
    const job = (change) => Object.assign({ step: "apply", name: "nord", shown: false, downloaded: false }, change);
    for (const [label, running, published, card, want] of [
        ["the applied theme's publish closes before the answer", job({}), "nord", plain, true],
        ["a publish with no card closes", job({}), "nord", null, true],
        ["the wallpaper offer waits for the answer", job({}), "nord", offered, false],
        ["an apply after the download closes over the offer", job({ downloaded: true }), "nord", offered, true],
        ["the displayed theme publishes nothing, so it waits", job({ shown: true }), "nord", plain, false],
        ["another theme's publish waits", job({}), "akane", plain, false],
        ["an install waits", job({ step: "install" }), "nord", plain, false],
        ["no job waits", null, "nord", plain, false]
    ]) assert.equal(logic.closesOnPublish(running, published, card), want, label);

    // Sizes and progress.
    assert.equal(logic.sizeText(41617647), "42 MB");
    assert.equal(logic.sizeText(1), "1 MB");
    assert.equal(logic.progressText(null), "");
    assert.equal(logic.progressText({ name: "nord", state: null, bytes: 0, total: null }), "Starting the download");
    assert.equal(logic.progressText({ name: "nord", state: "downloading", bytes: 12000000, total: 41617647 }), "Downloading 12 of 42 MB");
    assert.equal(logic.progressText({ name: "nord", state: "downloading", bytes: 3000000, total: null }), "Downloading 3 MB");
    assert.equal(logic.progressText({ name: "nord", state: "verifying", bytes: 0, total: 41617647 }), "Checking the download");
    assert.equal(logic.progressText({ name: "nord", state: "unpacking", bytes: 0, total: 9 }), "Unpacking the wallpapers");
    assert.equal(logic.progressText({ name: "nord", state: "resuming", bytes: 0, total: 9 }), "resuming");
    assert.equal(logic.progressValue(null), null);
    assert.equal(logic.progressValue({ state: "downloading", bytes: 1000, total: 2000 }), 0.5);
    assert.equal(logic.progressValue({ state: "downloading", bytes: 3000, total: 2000 }), 1);
    assert.equal(logic.progressValue({ state: null, bytes: 0, total: null }), null);

    // Results.
    for (const [state, want] of [["applied", true], ["unchanged", true], ["partial", true], ["failed", false]])
        assert.equal(logic.applied({ state }), want, "applied " + state);
    assert.equal(logic.problem("install", "nord", { state: "ok", reason: null }, []), "");
    assert.equal(logic.problem("install", "nord", { state: "failed", reason: "exists" }, []), "Could not install Nord. A theme folder already exists. Choose another theme.");
    assert.equal(logic.problem("apply", "nord", { state: "applied", reason: null }, []), "");
    assert.equal(logic.problem("apply", "nord", { state: "unchanged", reason: null }, []), "");
    assert.equal(logic.problem("apply", "nord", { state: "partial", reason: null }, []), "Nord is on, but some apps did not change. The Themes panel lists them. Check their settings and apply the theme again.");
    assert.equal(logic.problem("apply", "nord", { state: "failed", reason: "busy" }, []), "Could not apply Nord. VGS is still changing a theme. Wait until it is finished.");
    assert.equal(logic.problem("download", "nord", { state: "ok", reason: null }, []), "");
    assert.equal(logic.problem("download", "nord", { state: "failed", reason: "sha256" }, []), "Could not download wallpapers for Nord. The downloaded file is not the one VGS expected. Try the download again.");
    assert.equal(logic.problem("update", "nord", { state: "ok", reason: null }, []), "");
    assert.equal(logic.problem("update", "nord", { state: "failed", reason: "changed" }, []), "Could not update wallpapers for Nord. The theme or catalog changed during the download. Reopen Wallpapers and try again.");
    assert.equal(logic.problem("set", "a.jpg", { state: "ok", reason: null }, []), "");
    assert.equal(logic.problem("set", "a.jpg", { state: "failed", reason: "outside" }, []), "Could not set a.jpg. This image is outside the available wallpaper folders. Choose another wallpaper.");
    assert.throws(() => logic.problem("remove", "nord", { state: "ok" }, []), /step="remove"/);
    // The service's notice for an answer the closed browser handed over.
    assert.equal(logic.applyNotice("nord", { state: "applied", reason: null }, []), null);
    assert.equal(logic.applyNotice("nord", { state: "unchanged", reason: null }, []), null);
    same(logic.applyNotice("nord", { state: "partial", reason: null }, []), { title: "Some apps did not take Nord", message: "The Themes panel lists them. Check their settings and apply the theme again.", tone: "warning", icon: "palette" });
    same(logic.applyNotice("nord", { state: "failed", reason: "busy" }, []), { title: "Could not apply Nord", message: "VGS is still changing a theme. Wait until it is finished.", tone: "danger", icon: "palette" });

    verifyWallpapers(logic);

    // File URLs encode each segment.
    assert.equal(files.fileUrl("/home/u/a b/#1?.jpg"), "file:///home/u/a%20b/%231%3F.jpg");
    assert.equal(files.stampedUrl("/home/u/a b.jpg", "12:34.5"), "file:///home/u/a%20b.jpg?12%3A34.5");
    assert.equal(files.stampedUrl("/t/a.jpg", 1790679199706), "file:///t/a.jpg?1790679199706");
}

// Qt::Key codes, from qnamespace.h.
const K = { Escape: 0x01000000, Tab: 0x01000001, Backtab: 0x01000002, Return: 0x01000004, Enter: 0x01000005, Home: 0x01000010, End: 0x01000011, Left: 0x01000012, Up: 0x01000013, Right: 0x01000014, Down: 0x01000015, PageUp: 0x01000016, PageDown: 0x01000017, A: 0x41, D: 0x44, I: 0x49, M: 0x4d, S: 0x53, W: 0x57, Q: 0x51, Space: 0x20 };

// Theme keys: [label, key, shift, control, alt, meta, action].
const THEME_KEYS = [
    ["Up steps back", K.Up, false, false, false, false, "back"],
    ["Down steps forward", K.Down, false, false, false, false, "forward"],
    ["Return activates", K.Return, false, false, false, false, "activate"],
    ["Escape closes or clears", K.Escape, false, false, false, false, "close"],
    ["Tab switches to the next top tab", K.Tab, false, false, false, false, "tab-next"],
    ["Shift+Tab switches to the previous top tab", K.Tab, true, false, false, false, "tab-previous"],
    ["Backtab switches to the previous top tab", K.Backtab, false, false, false, false, "tab-previous"],
    ["Ctrl+Tab switches to the next top tab", K.Tab, false, true, false, false, "tab-next"],
    ["Ctrl+Shift+Tab switches to the previous top tab", K.Tab, true, true, false, false, "tab-previous"],
    ["Ctrl+PageDown switches to the next top tab", K.PageDown, false, true, false, false, "tab-next"],
    ["Ctrl+PageUp switches to the previous top tab", K.PageUp, false, true, false, false, "tab-previous"],
    ["Alt+I passes on", K.I, false, false, true, false, ""],
    ["Alt+Left passes on", K.Left, false, false, true, false, ""],
    ["plain I passes to the filter", K.I, false, false, false, false, ""],
    ["a Meta chord passes on", K.I, false, false, true, true, ""]
];

// Wallpaper keys: [label, key, shift, control, alt, meta, scoped, action].
const WALLPAPER_KEYS = [
    ["Left steps back", K.Left, false, false, false, false, false, "back"],
    ["Up steps back", K.Up, false, false, false, false, false, "back"],
    ["Right steps forward", K.Right, false, false, false, false, false, "forward"],
    ["Down steps forward", K.Down, false, false, false, false, false, "forward"],
    ["Home goes first", K.Home, false, false, false, false, false, "first"],
    ["End goes last", K.End, false, false, false, false, false, "last"],
    ["Return activates", K.Return, false, false, false, false, false, "activate"],
    ["Enter activates", K.Enter, false, false, false, false, false, "activate"],
    ["Escape closes", K.Escape, false, false, false, false, false, "close"],
    ["Alt+S flips the source", K.S, false, false, true, false, false, "source"],
    ["Alt+S flips the source beside the scope", K.S, false, false, true, false, true, "source"],
    ["plain S passes on", K.S, false, false, false, false, false, ""],
    ["plain A passes on", K.A, false, false, false, false, false, ""],
    ["plain D passes on", K.D, false, false, false, false, false, ""],
    ["Alt+M does nothing without the scope", K.M, false, false, true, false, false, ""],
    ["Alt+M flips the scope", K.M, false, false, true, false, true, "scope"],
    ["plain W passes on beside the scope", K.W, false, false, false, false, true, ""],
    ["Tab switches to the next top tab", K.Tab, false, false, false, false, false, "tab-next"],
    ["Shift+Tab switches to the previous top tab", K.Tab, true, false, false, false, false, "tab-previous"],
    ["Backtab switches to the previous top tab", K.Backtab, false, false, false, false, true, "tab-previous"],
    ["Ctrl+Tab switches to the next top tab", K.Tab, false, true, false, false, false, "tab-next"],
    ["Ctrl+Shift+Tab switches to the previous top tab", K.Tab, true, true, false, false, false, "tab-previous"],
    ["Ctrl+PageDown switches to the next top tab", K.PageDown, false, true, false, false, false, "tab-next"],
    ["Ctrl+PageUp switches to the previous top tab", K.PageUp, false, true, false, false, true, "tab-previous"],
    ["Left steps back beside the scope", K.Left, false, false, false, false, true, "back"],
    ["a control chord passes on", K.S, false, true, true, false, true, ""],
    ["a meta chord passes on", K.Return, false, false, false, true, false, ""],
    ["Q passes on", K.Q, false, false, false, false, true, ""],
    ["Space passes to the filter", K.Space, false, false, false, false, false, ""]
];

// The wallpaper view: sources, scopes, cards, the offer card, the keys
// and the selection.
function verifyWallpapers(logic) {
    same(logic.WALLPAPER_SOURCES.map(s => [s.source, s.icon]), [["theme", "eye"], ["all", "eye-off"]]);
    for (const s of logic.WALLPAPER_SOURCES) assert.ok(typeof s.switchLabel === "string" && s.switchLabel !== "", s.source + " names its source line");
    same(logic.SCREEN_SCOPES.map(s => s.scope), ["every", "this"]);
    for (const s of logic.SCREEN_SCOPES) assert.ok(typeof s.label === "string" && s.label !== "", s.scope + " names its scope");

    for (const [label, key, shift, control, alt, meta, action] of THEME_KEYS)
        assert.equal(logic.themeAction(key, shift, control, alt, meta), action, label);
    for (const [label, key, shift, control, alt, meta, scoped, action] of WALLPAPER_KEYS)
        assert.equal(logic.wallpaperAction(key, shift, control, alt, meta, scoped), action, label);

    for (const [count, want] of [[0, false], [1, false], [2, true], [3, true]])
        assert.equal(logic.scopeShown(count), want, "scope shown with " + count + " screens");
    assert.equal(logic.screenScope(1, 2), "this");
    assert.equal(logic.screenScope(0, 2), "every");
    assert.equal(logic.screenScope(1, 1), "every", "one screen leaves every screen");
    assert.equal(logic.setScreen("every", "DP-1"), "*");
    assert.equal(logic.setScreen("this", "DP-1"), "DP-1");
    assert.throws(() => logic.setScreen("this", ""), /screen="" none/);
    assert.throws(() => logic.setScreen("some", "DP-1"), /scope="some" want=every\|this/);
    const own = { "DP-1": "/u/own.png" };
    assert.equal(logic.shownPath("every", "/t/a.png", own, "DP-1"), "/t/a.png", "every screen shows the current image");
    assert.equal(logic.shownPath("this", "/t/a.png", own, "DP-1"), "/u/own.png", "this screen shows its own image");
    assert.equal(logic.shownPath("this", "/t/a.png", own, "HDMI-A-1"), "/t/a.png", "a screen without its own shows the current image");
    assert.throws(() => logic.shownPath("some", "", {}, "DP-1"), /scope="some"/);

    // The card rule: installed, pinned with bytes; not unpacked, or
    // unpacked from another archive.
    const catalog = (installed, imagery, imageryInstalled, imageryUpdate) => [Object.assign(entry("nord", installed, imagery, imageryInstalled), { imageryUpdate })];
    for (const [label, entries, want] of [
        ["missing wallpapers download", catalog(true, pin(4000000), false, false), "download"],
        ["a newer archive updates", catalog(true, pin(4000000), true, true), "update"],
        ["current wallpapers offer nothing", catalog(true, pin(4000000), true, false), null],
        ["not installed offers nothing", catalog(false, pin(4000000), false, false), null],
        ["no pin offers nothing", catalog(true, null, false, false), null],
        ["an empty archive offers nothing", catalog(true, pin(0), false, false), null],
        ["another package's entry offers nothing", [entry("akane", true, pin(9), false)], null],
        ["a failed catalog offers nothing", null, null]
    ]) assert.equal(logic.wallpaperOffer(entries, "nord"), want, label);

    const images = [
        { background: "a.jpg", theme: "akane", name: "Morning", path: "/t/akane/backgrounds/a.jpg" },
        { background: "u.jpg", theme: null, name: null, path: "/u/u.jpg" },
        { background: "a.jpg", theme: "nord", name: "Blue Ridge", path: "/t/nord/backgrounds/a.jpg" },
        { background: "b.jpg", theme: "nord", name: null, path: "/t/nord/backgrounds/b.jpg" }
    ];
    const cardRow = c => [c.kind, c.key, c.path, c.theme, c.name === undefined ? null : c.name];
    same(logic.wallpaperCards(images, catalog(true, pin(4000000), true, false), "nord", "theme").map(cardRow), [
        ["image", "/t/nord/backgrounds/a.jpg", "/t/nord/backgrounds/a.jpg", "nord", "Blue Ridge"],
        ["image", "/t/nord/backgrounds/b.jpg", "/t/nord/backgrounds/b.jpg", "nord", null]
    ], "theme lists the applied package's images");
    const updating = logic.wallpaperCards(images, catalog(true, pin(4000000), true, true), "nord", "theme");
    same(updating.map(cardRow).slice(2), [["update", "update", null, "nord", null]], "the update card comes last");
    const downloading = logic.wallpaperCards([], catalog(true, pin(4000000), false, false), "nord", "theme");
    same(downloading.map(cardRow), [["download", "download", null, "nord", null]]);
    for (const offer of [updating[2], downloading[0]]) assert.ok(typeof offer.label === "string" && offer.label !== "", offer.kind + " card names itself");
    same(logic.wallpaperCards(images, catalog(true, pin(4000000), true, true), "nord", "all").map(cardRow), [
        ["image", "/t/akane/backgrounds/a.jpg", "/t/akane/backgrounds/a.jpg", "akane", "Morning"],
        ["image", "/t/nord/backgrounds/a.jpg", "/t/nord/backgrounds/a.jpg", "nord", "Blue Ridge"],
        ["image", "/t/nord/backgrounds/b.jpg", "/t/nord/backgrounds/b.jpg", "nord", null],
        ["image", "/u/u.jpg", "/u/u.jpg", null, null]
    ], "all lists every package's images, the user folder last, and no card");
    same(logic.wallpaperCards(images, null, "vgs", "theme"), [], "a package with no images and no catalog has no card");
    assert.throws(() => logic.wallpaperCards(images, null, "nord", "some"), /source="some" want=theme\|all/);

    // Wallpaper filter rows: [label, filter, wanted card keys].
    const wallpaperList = logic.wallpaperCards(images, catalog(true, pin(4000000), true, true), "nord", "theme");
    const wallpaperFilterRows = [
        ["name match in any case", "BLUE", ["/t/nord/backgrounds/a.jpg"]],
        ["file-name match", "b.jpg", ["/t/nord/backgrounds/b.jpg"]],
        ["no match", "black", []],
        ["empty filter keeps all", "", ["/t/nord/backgrounds/a.jpg", "/t/nord/backgrounds/b.jpg", "update"]],
        ["offer card hidden by a non-empty filter", "update", []],
        ["unnamed card matches by file name", "B.JPG", ["/t/nord/backgrounds/b.jpg"]]
    ];
    for (const [label, filter, want] of wallpaperFilterRows)
        same(logic.wallpaperShown(wallpaperList, filter).map(c => c.key), want, label);

    const list = logic.wallpaperCards(images, catalog(true, pin(4000000), true, true), "nord", "theme");
    assert.equal(logic.wallpaperSelection(list, "/t/nord/backgrounds/b.jpg"), 1);
    assert.equal(logic.wallpaperSelection(list, "update"), 2);
    assert.equal(logic.wallpaperSelection(list, "/u/u.jpg"), 0, "an image the source lacks selects the first");
    assert.equal(logic.wallpaperSelection([], ""), 0);

    // The name under the rail: [label, selected card, wanted name].
    for (const [label, card, want] of [
        ["a named image shows its name", list[0], "Blue Ridge"],
        ["an image without a name shows none", list[1], ""],
        ["an offer card shows none", list[2], ""],
        ["no selection shows none", null, ""]
    ]) assert.equal(logic.wallpaperName(card), want, label);

    assert.equal(logic.wallpaperEmpty(false, "theme", "nord", [], "", []).text, "Loading wallpapers");
    assert.equal(logic.wallpaperEmpty(true, "theme", "tokyo-night", [], "", []).text, "Tokyo Night has no wallpapers");
    assert.equal(logic.wallpaperEmpty(true, "all", "nord", [], "", []).text, "No wallpaper is installed");
    for (const [label, loaded, source, cards, filter, kind, action] of [
        ["loading under a filter", false, "theme", [], "x", "loading", false],
        ["a theme without wallpapers", true, "theme", [], "x", "no-wallpapers", false],
        ["no installed wallpapers", true, "all", [], "x", "no-wallpapers", false],
        ["a hidden download offer has no image", true, "theme", downloading, "x", "no-wallpapers", false],
        ["a filter hides existing wallpapers", true, "theme", list, "x", "no-matches", true],
        ["a filter hides every source", true, "all", list, "x", "no-matches", true]
    ]) {
        const state = logic.wallpaperEmpty(loaded, source, "nord", cards, filter, []);
        assert.equal(state.kind, kind, label);
        assert.equal(state.actionText !== "", action, label + " recovery action");
        if (kind === "no-wallpapers")
            assert.equal(state.text, logic.wallpaperEmpty(loaded, source, "nord", cards, "", []).text, label + " keeps its no-wallpapers line");
    }
}

const files = load(path.join(dir, "Files.js"));
const source = fs.readFileSync(file, "utf8");
const scratchRoot = os.tmpdir();
fs.mkdirSync(scratchRoot, { recursive: true });
const temp = fs.mkdtempSync(path.join(scratchRoot, "themes-browser-control-"));
const keyNavLogic = path.join(__dirname, "..", "shell", "Ui", "foundation", "KeyNavLogic.js");
function writeLogicCopy(text, name) {
    const out = path.join(temp, name);
    fs.writeFileSync(out, text
        .replace('.import qs.Ui 1.0 as Ui', `.import "${keyNavLogic}" as KeyNavLogic`)
        .replace(/Ui\.KeyNavLogic/g, "KeyNavLogic"));
    return out;
}
const logicCopy = writeLogicCopy(source, "BrowserLogic.js");
verify(load(logicCopy), files);

// Each control removes one rule from a copy of the logic and keeps the
// text around it. The suite must fail on every copy.
const CONTROLS = [
    ["a filter does not cause absent wallpapers", 'filter !== "" && cards.some(function (card) { return card.kind === "image"; })', 'filter !== ""'],
    ["a plate centres its line by the line box", "return Math.round((box - capTop - baseline) / 2);", "return Math.round((box - 24) / 2);"],
    ["insecure URLs are not connection failures", '/(?:redirect-)?not-https/', '/^$/'],
    ["a missing terminal is not a missing theme", '/launcher-missing/', '/^$/'],
    ["diagnostics stay out of display text", 'function reasonText(reason) {', 'function reasonText(reason) { return String(reason);'],
    ["payload unknown key", "if (PAYLOAD_KEYS.indexOf(keys[i]) === -1) throw", "if (false) throw"],
    ["payload view", 'if (viewNames().indexOf(raw.view) === -1) throw', "if (false) throw"],
    ["shadowed skipped", 'if (p.state === "shadowed") continue;', ""],
    ["listed name wins", "if (hasOwn(listed, e.name)) continue;", ""],
    ["catalog install only", "hasOwn(catalog, p.name) && catalog[p.name].installed ? catalog[p.name] : null", "hasOwn(catalog, p.name) ? catalog[p.name] : null"],
    ["first image", "if (image.theme !== null && !hasOwn(first, image.theme)) first[image.theme] = image.path;", "if (image.theme !== null) first[image.theme] = image.path;"],
    ["catalog card leaves the wallpaper unset", "            image: null,", "            image: e.previewPath,"],
    ["catalog install leaves the wallpaper unset", "image: hasOwn(first, p.name) ? first[p.name] : null,", "image: hasOwn(first, p.name) ? first[p.name] : \"/unexpected.jpg\","],
    ["name order", "out.sort(", "[].sort("],
    ["a stated display name titles the package", "&& packages[i].displayName !== null) return packages[i].displayName;", "&& false) return packages[i].displayName;"],
    ["a card takes the listed display name", "label: label(p.name, packages),", "label: label(p.name, null),"],
    ["the empty line takes the listed display name", 'label(applied, packages) + " has no wallpapers"', 'label(applied, null) + " has no wallpapers"'],
    ["a failure line takes the listed display name", '"Could not apply " + label(name, packages) + ". "', '"Could not apply " + label(name, null) + ". "'],
    ["a notice title takes the listed display name", 'title: "Could not apply " + label(name, packages)', 'title: "Could not apply " + label(name, null)'],
    ["label matches", "|| card.label.toLowerCase().indexOf(needle) !== -1", ""],
    ["one list holds every theme", "return list.filter(function (card) { return matches(card, text); });", "return list.filter(function (card) { return card.installed && matches(card, text); });"],
    ["printable only", "return code >= 32 && code !== 127;", "return true;"],
    ["offer only when displayed", "card.installed && card.displayed && card.imagery", "card.installed && card.imagery"],
    ["offer only with bytes", "&& card.imagery.size > 0", ""],
    ["the publish closes, not the answer", "return !offersAfterApply(job.downloaded, card);", "return false;"],
    ["the offer waits for the answer", "return !offersAfterApply(job.downloaded, card);", "return true;"],
    ["the apply after the download offers nothing", "return !downloaded && downloadOffer(card);", "return downloadOffer(card);"],
    ["the displayed theme waits for the answer", "|| job.shown ||", "||"],
    ["only the applied theme's publish closes", "|| published !== job.name) return false;", ") return false;"],
    ["only an apply closes on the publish", "|| job.step !== \"apply\" ||", "||"],
    ["an applied partial notice warns", 'The Themes panel lists them. Check their settings and apply the theme again.", tone: "warning"', 'The Themes panel lists them. Check their settings and apply the theme again.", tone: "danger"'],
    ["rail key holds the generation", "return JSON.stringify([generation, key]);", "return JSON.stringify([key]);"],
    ["key holds the preview inputs", "return JSON.stringify([card.name, card.label, card.previewImage, card.palette, card.tokens, card.terminal]);", "return JSON.stringify([card.name, card.label]);"],
    ["swatches read every slot", "var SWATCH_COUNT = 16;", "var SWATCH_COUNT = 8;"],
    ["swatches are opaque", 'out.push(value.slice(0, 7) + "ff");', "out.push(value);"],
    ["swatches need every colour", 'if (typeof value !== "string") return null;', 'if (typeof value !== "string") continue;'],
    ["partial names the panel", 'if (result.state === "partial") return', 'if (false) return'],
    ["shared Ctrl+Tab switches top tabs", "if (key === K.Tab || key === K.PageDown) return shift ? TAB_ACTIONS.previous : TAB_ACTIONS.next;", "if (false) return shift ? TAB_ACTIONS.previous : TAB_ACTIONS.next;"],
    ["plain Tab switches top tabs", "if (key === K.Tab || key === K.Backtab) return (shift || key === K.Backtab) ? TAB_ACTIONS.previous : TAB_ACTIONS.next;", "if (false) return (shift || key === K.Backtab) ? TAB_ACTIONS.previous : TAB_ACTIONS.next;"],
    ["no Alt key acts in the theme view", "if (control || alt) return \"\";", "if (control) return \"\";"],
    ["wallpaper meta chords pass on", 'function wallpaperAction(key, shift, control, alt, meta, scoped) {\n    if (meta) return "";', 'function wallpaperAction(key, shift, control, alt, meta, scoped) {'],
    ["wallpaper source uses Alt", "if (key === KEY.S) return \"source\";", "if (false) return \"source\";"],
    ["wallpaper scope uses Alt+M", "if (key === KEY.M) return scoped ? \"scope\" : \"\";", "if (false) return scoped ? \"scope\" : \"\";"],
    ["scope needs two screens", "return screenCount >= 2;", "return screenCount >= 1;"],
    ["hidden scope is every screen", "return scopeShown(screenCount) ? SCREEN_SCOPES[index].scope : SCREEN_SCOPES[0].scope;", "return SCREEN_SCOPES[index].scope;"],
    ["this screen shows its own", "return hasOwn(screenPaths, name) ? screenPaths[name] : current;", "return current;"],
    ["offer needs an install", "if (!e.installed || e.imagery === null", "if (e.imagery === null"],
    ["offer needs bytes", " || !(e.imagery.size > 0)", ""],
    ["update card", 'return e.imageryUpdate ? "update" : null;', "return null;"],
    ["theme source is the applied package", "return i.theme === applied; }).map(card);", "return true; }).map(card);"],
    ["user folder last", "return packaged.concat(user).map(card);", "return images.map(card);"],
    ["wallpaper cards carry names", "name: image.name === undefined ? null : image.name", "name: null"],
    ["wallpaper name matches", "return name.toLowerCase().indexOf(needle) !== -1 || card.background.toLowerCase().indexOf(needle) !== -1;", "return card.background.toLowerCase().indexOf(needle) !== -1;"],
    ["wallpaper offer matches only empty filters", "if (card.kind !== \"image\") return false;", ""],
    ["an offer card shows no name under the rail", 'card !== null && card.kind === "image" && card.name !== null', "card !== null && card.name !== null"]
];

try {
    for (const [label, needle, replacement] of CONTROLS) {
        assert.equal(source.split(needle).length, 2, `control "${label}": the text to replace must occur once`);
        const mutant = writeLogicCopy(source.replace(needle, () => replacement), "BrowserLogic-" + label.replace(/[^A-Za-z0-9]+/g, "-") + ".js");
        let failed = false;
        try {
            verify(load(mutant), files);
        } catch (e) {
            failed = true;
        }
        assert.ok(failed, `control "${label}": the suite passed on logic without that rule`);
    }
    // Files.js's control: a stamped URL that drops its stamp.
    const filesSource = fs.readFileSync(path.join(dir, "Files.js"), "utf8");
    const stampNeedle = 'return fileUrl(path) + "?" + encodeURIComponent(String(stamp));';
    assert.equal(filesSource.split(stampNeedle).length, 2, "control \"stamp in the URL\": the text to replace must occur once");
    const filesMutant = path.join(temp, "Files.js");
    fs.writeFileSync(filesMutant, filesSource.replace(stampNeedle, () => "return fileUrl(path);"));
    let stampFailed = false;
    try {
        verify(load(logicCopy), load(filesMutant));
    } catch (e) {
        stampFailed = true;
    }
    assert.ok(stampFailed, "control \"stamp in the URL\": the suite passed on files without the stamp");
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}
console.log(`test-themes-browser: ok payloads=${PAYLOAD_REFUSED.length} edits=${EDITS.length} keys=${WALLPAPER_KEYS.length} controls=${CONTROLS.length + 1}`);
