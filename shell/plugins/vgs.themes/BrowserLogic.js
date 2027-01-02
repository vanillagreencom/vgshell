.pragma library
.import qs.Ui 1.0 as Ui

// Keep view decisions free of QML objects and I/O so
// scripts/test-themes-browser.js can run them under Node.

// The overlay's views, one row each: the payload's `view` and the global
// shortcut, `vgs.themes:<name>`, that Service.qml registers to open or close
// it, with the shortcut's description, and `source`, the file beside
// Browser.qml that draws it. The first view is the one a payload without
// `view` opens. A view is one row here and its file.
var VIEWS = [
    { name: "themes", label: "Themes", description: "Theme browser", source: "ThemeView.qml" },
    { name: "wallpapers", label: "Wallpapers", description: "Wallpaper browser", source: "WallpaperView.qml" }
];
var PAYLOAD_KEYS = ["view"];

// How often the browser reads `last.downloading` while a download it
// started runs: the capability's `last` is a getter no binding follows.
var PROGRESS_POLL_MS = 250;

// A wallpaper size is shown in decimal megabytes, as a release page shows
// its assets.
var MEGABYTE = 1000000;

// The apply result states in which the package is the applied one; a
// partial apply lands every target but the failed ones.
var APPLIED_STATES = ["applied", "unchanged", "partial"];

function hasOwn(obj, key) {
    return obj !== null && typeof obj === "object" && Object.prototype.hasOwnProperty.call(obj, key);
}

function viewNames() {
    return VIEWS.map(function (v) { return v.name; });
}

function viewSource(name) {
    for (var i = 0; i < VIEWS.length; i++)
        if (VIEWS[i].name === name) return VIEWS[i].source;
    throw new Error("view=" + JSON.stringify(name) + " unknown");
}

// The view a summon's payload TEXT names. A payload is a JSON object whose
// only key is `view`, one of VIEWS; `{}` names the first. Anything else
// throws, so the host refuses the summon with `open-failed`.
function parsePayload(text) {
    var raw;
    try {
        raw = JSON.parse(text === undefined || text === null || text === "" ? "{}" : text);
    } catch (e) {
        throw new Error("payload=not-json");
    }
    if (raw === null || typeof raw !== "object" || Array.isArray(raw)) throw new Error("payload=not-object");
    var keys = Object.keys(raw);
    for (var i = 0; i < keys.length; i++)
        if (PAYLOAD_KEYS.indexOf(keys[i]) === -1) throw new Error("payload=unknown-key key=" + keys[i]);
    if (!hasOwn(raw, "view")) return { view: VIEWS[0].name };
    if (viewNames().indexOf(raw.view) === -1) throw new Error("payload=view got=" + JSON.stringify(raw.view));
    return { view: raw.view };
}

// Package NAME as the browser titles it: the display name its row of the
// last list's PACKAGES states, else the name with dashes and underscores
// as spaces and each word starting in upper case. PACKAGES is null before
// a list arrives; a refused or shadowed row states no display name.
function label(name, packages) {
    for (var i = 0; packages !== null && i < packages.length; i++)
        if (packages[i].name === name && packages[i].displayName !== null) return packages[i].displayName;
    return String(name).replace(/[-_]+/g, " ").replace(/\b\w/g, function (c) { return c.toUpperCase(); });
}

// One card per theme, in name order, from the last list's PACKAGES, the
// catalog's ENTRIES (null when the catalog failed) and the image list's
// IMAGES (null when it failed); CURRENT is the displayed package's name.
// A listed package is the card for its name, since it is what an apply
// applies: a shadowed row is skipped, a catalog install carries its
// entry's wallpaper pin, and a catalog entry of a listed name adds no
// card. Every other catalog entry is a card that is not installed.
// A card's previewImage is the package preview the list or the catalog
// names, or null. A card's image is its package's first image, else null
// for a card drawn from its background.
//
// A card is { name, label, source, state, reason, installed, palette,
// tokens, terminal, previewImage, image, imagery, displayed }: `source`
// the list's (`shipped`, `installed`) or `catalog`; `state` `ok` or
// `refused`; `palette` the `#rrggbbaa` palette group or null; `imagery`
// null, or the wallpaper archive's { size, installed }.
function cards(packages, entries, images, current) {
    var catalog = {};
    var first = {};
    var listed = {};
    var out = [];
    var i;
    for (i = 0; entries !== null && i < entries.length; i++) catalog[entries[i].name] = entries[i];
    for (i = 0; images !== null && i < images.length; i++) {
        var image = images[i];
        if (image.theme !== null && !hasOwn(first, image.theme)) first[image.theme] = image.path;
    }
    for (i = 0; i < packages.length; i++) {
        var p = packages[i];
        if (p.state === "shadowed") continue;
        listed[p.name] = true;
        var entry = hasOwn(catalog, p.name) && catalog[p.name].installed ? catalog[p.name] : null;
        out.push({
            name: p.name,
            label: label(p.name, packages),
            source: p.source,
            state: p.state,
            reason: p.reason,
            installed: true,
            palette: p.palette,
            tokens: p.tokens,
            terminal: p.terminal,
            previewImage: p.previewPath,
            image: hasOwn(first, p.name) ? first[p.name] : null,
            imagery: entry === null || entry.imagery === null ? null : { size: entry.imagery.size, installed: entry.imageryInstalled },
            displayed: p.state === "ok" && p.name === current
        });
    }
    for (i = 0; entries !== null && i < entries.length; i++) {
        var e = entries[i];
        if (hasOwn(listed, e.name)) continue;
        out.push({
            name: e.name,
            label: label(e.name, packages),
            source: "catalog",
            state: "ok",
            reason: null,
            installed: false,
            palette: e.palette,
            tokens: e.tokens === null ? { palette: e.palette } : Object.assign({ palette: e.palette }, e.tokens),
            terminal: e.terminal,
            previewImage: e.previewPath,
            image: null,
            imagery: e.imagery === null ? null : { size: e.imagery.size, installed: false },
            displayed: false
        });
    }
    out.sort(function (a, b) { return a.name < b.name ? -1 : a.name > b.name ? 1 : 0; });
    return out;
}

function matches(card, text) {
    var needle = String(text).toLowerCase();
    return needle === "" || card.name.toLowerCase().indexOf(needle) !== -1 || card.label.toLowerCase().indexOf(needle) !== -1;
}

function shown(list, text) {
    return list.filter(function (card) { return matches(card, text); });
}

// Rebuild a card when its label, preview or theme values change. Wallpaper
// replacement has its own generation in railKey, so reopening unchanged
// content can reuse its decoded image.
function cardKey(card) {
    return JSON.stringify([card.name, card.label, card.previewImage, card.palette, card.tokens, card.terminal]);
}

// The sixteen colours the selected theme card lays across its foot in two
// rows of eight: its terminal slots color0 to color15, in slot order, each
// fully opaque, so the card draws the theme's exact values.
var SWATCH_COUNT = 16;

// The `#rrggbbff` colours of a card's TERMINAL slots, or null when it has
// none or lacks one, as a refused package's card does.
function swatches(terminal) {
    var out = [];
    for (var i = 0; i < SWATCH_COUNT; i++) {
        var value = hasOwn(terminal, "color" + i) ? terminal["color" + i] : null;
        if (typeof value !== "string") return null;
        out.push(value.slice(0, 7) + "ff");
    }
    return out;
}

// The identity of a card on a rail from its KEY and the view's
// GENERATION, the changed package's image stamp: a new stamp rebuilds
// its cards, so each reads its image again. The carousel hands a card's
// content its entry once, and keeps a card whose identity stayed.
function railKey(key, generation) {
    return JSON.stringify([generation, key]);
}

// The top, from a box's top, of a line whose ink is centred in that box,
// BOX high: its ink runs from the first line's capital top, CAPTOP under
// the line's top, to the last line's baseline, BASELINE under it. A line
// box holds the descent too, so its own centre is under the capitals.
function inkCentredTop(box, capTop, baseline) {
    return Math.round((box - capTop - baseline) / 2);
}

function selection(list, name) {
    for (var i = 0; i < list.length; i++)
        if (list[i].name === name) return i;
    return 0;
}

function typable(text) {
    if (typeof text !== "string" || text.length !== 1) return false;
    var code = text.charCodeAt(0);
    return code >= 32 && code !== 127;
}

// The filter TEXT after EDIT: { kind: "type", text } appends a typable
// character, `erase` removes the last character, `eraseWord` the last word
// and the spaces after it, `clear` everything.
function editFilter(text, edit) {
    switch (edit.kind) {
    case "type":
        if (!typable(edit.text)) throw new Error("filter-edit=type text=" + JSON.stringify(edit.text));
        return text + edit.text;
    case "erase":
        return text.slice(0, -1);
    case "eraseWord":
        return text.replace(/\s+$/, "").replace(/\S+$/, "");
    case "clear":
        return "";
    default:
        throw new Error("filter-edit=" + JSON.stringify(edit.kind));
    }
}

function downloadOffer(card) {
    return card !== null && card.installed && card.displayed && card.imagery !== null && !card.imagery.installed && card.imagery.size > 0;
}

// Whether an apply of CARD, the package's card as applied, ends in the
// wallpaper offer. An apply that follows the download (DOWNLOADED) never
// offers it again.
function offersAfterApply(downloaded, card) {
    return !downloaded && downloadOffer(card);
}

// Whether the theme view ends its running JOB, { step, name, shown,
// downloaded }, when Theme publishes the package PUBLISHED, CARD being
// that package's card as applied. The theme is then drawn; the judge
// writes applied.json and runs the applications' reload hooks after the
// theme file, so the view closes at once and hands the answer to the
// service. It waits for the answer instead for an apply of the theme it
// found displayed (`shown`), which publishes nothing, for another
// package's publish, and while the wallpaper offer needs the answer.
function closesOnPublish(job, published, card) {
    if (job === null || job.step !== "apply" || job.shown || published !== job.name) return false;
    return !offersAfterApply(job.downloaded, card);
}

function sizeText(bytes) {
    return Math.max(1, Math.round(bytes / MEGABYTE)) + " MB";
}

// The line a running download shows, from `last.downloading`: its step
// and, while it downloads, the bytes so far of the total. A step the
// runner adds is shown by its own name.
function progressText(downloading) {
    if (downloading === null) return "";
    switch (downloading.state) {
    case null:
        return "Starting the download";
    case "downloading":
        return "Downloading " + (downloading.total === null ? sizeText(downloading.bytes) : Math.round(downloading.bytes / MEGABYTE) + " of " + sizeText(downloading.total));
    case "verifying":
        return "Checking the download";
    case "unpacking":
        return "Unpacking the wallpapers";
    default:
        return String(downloading.state);
    }
}

function progressValue(downloading) {
    if (downloading === null || downloading.total === null || downloading.total <= 0) return null;
    return Math.min(1, downloading.bytes / downloading.total);
}

// The wallpaper view's sources, in the order its source line flips them:
// the applied package's images, or every package's and the user folder's.
// `switchLabel` and `icon` are what the line draws while the source is
// shown, naming the other one.
var WALLPAPER_SOURCES = [
    { source: "theme", switchLabel: "Show all", icon: "eye" },
    { source: "all", switchLabel: "Show theme", icon: "eye-off" }
];

// The wallpaper view's monitor scopes, in its scope control's order; the
// first is the one each open starts on and the only one with a single
// screen.
var SCREEN_SCOPES = [
    { scope: "every", label: "All displays" },
    { scope: "this", label: "This display" }
];

// The theme capability's `set` screen that shows an image on every screen
// and clears each screen's own (docs/architecture/themes.md § Backgrounds).
var EVERY_SCREEN = "*";

// Letter key codes the browsers read (Qt::Key in qnamespace.h). The
// standard navigation keys come from qs.Ui KeyNavLogic.
var KEY = {
    M: 0x4d,
    S: 0x53,
    W: 0x57
};
var ESCAPE_KEY = 0x01000000;

var TAB_ACTIONS = { next: "tab-next", previous: "tab-previous" };

function tabAction(key, shift, control, alt, meta) {
    if (alt || meta) return "";
    const K = Ui.KeyNavLogic.KEY;
    if (control) {
        if (key === K.Tab || key === K.PageDown) return shift ? TAB_ACTIONS.previous : TAB_ACTIONS.next;
        if (key === K.Backtab || key === K.PageUp) return TAB_ACTIONS.previous;
        return "";
    }
    if (key === K.Tab || key === K.Backtab) return (shift || key === K.Backtab) ? TAB_ACTIONS.previous : TAB_ACTIONS.next;
    return "";
}

// The theme browser's control keys. No Alt key acts, so a letter typed
// with Alt neither filters nor runs anything.
function themeAction(key, shift, control, alt, meta) {
    if (meta) return "";
    const tab = tabAction(key, shift, control, alt, meta);
    if (tab !== "") return tab;
    if (control || alt) return "";
    const K = Ui.KeyNavLogic.KEY;
    switch (key) {
    case K.Left:
    case K.Up: return "back";
    case K.Right:
    case K.Down: return "forward";
    case K.Home: return "first";
    case K.End: return "last";
    case K.Return:
    case K.Enter: return "activate";
    case ESCAPE_KEY: return "close";
    default: return "";
    }
}

// The wallpaper view's keys. Letter shortcuts use Alt so the same rule
// holds beside the theme view's filter.
var WALLPAPER_KEYS = [
    { key: Ui.KeyNavLogic.KEY.Left, action: "back" },
    { key: Ui.KeyNavLogic.KEY.Up, action: "back" },
    { key: Ui.KeyNavLogic.KEY.Right, action: "forward" },
    { key: Ui.KeyNavLogic.KEY.Down, action: "forward" },
    { key: Ui.KeyNavLogic.KEY.Home, action: "first" },
    { key: Ui.KeyNavLogic.KEY.End, action: "last" },
    { key: Ui.KeyNavLogic.KEY.Return, action: "activate" },
    { key: Ui.KeyNavLogic.KEY.Enter, action: "activate" },
    { key: ESCAPE_KEY, action: "close" }
];

// The action of KEY, a Qt key code. One of `back`, `forward`, `first`,
// `last`, `activate`, `close`, `source`, `scope`, `tab-next`,
// `tab-previous`, or "" for a key that passes on.
function wallpaperAction(key, shift, control, alt, meta, scoped) {
    if (meta) return "";
    const tab = tabAction(key, shift, control, alt, meta);
    if (tab !== "") return tab;
    if (control) return "";
    if (alt) {
        if (key === KEY.S) return "source";
        if (key === KEY.M) return scoped ? "scope" : "";
        return "";
    }
    for (var i = 0; i < WALLPAPER_KEYS.length; i++) {
        var row = WALLPAPER_KEYS[i];
        if (row.key !== key) continue;
        return row.action;
    }
    return "";
}

function scopeShown(screenCount) {
    return screenCount >= 2;
}

function screenScope(index, screenCount) {
    return scopeShown(screenCount) ? SCREEN_SCOPES[index].scope : SCREEN_SCOPES[0].scope;
}

// The `set` screen for SCOPE: every screen, or the output NAME the view
// shows on.
function setScreen(scope, name) {
    switch (scope) {
    case "every":
        return EVERY_SCREEN;
    case "this":
        if (typeof name !== "string" || name === "") throw new Error("screen=" + JSON.stringify(name) + " none");
        return name;
    default:
        throw new Error("scope=" + JSON.stringify(scope) + " want=every|this");
    }
}

// The image SCOPE shows now, from backgrounds.json's CURRENT path, "" for
// none, and SCREENPATHS, each output's own image: the current image for
// every screen, and the output NAME's own, else the current image, for
// this one.
function shownPath(scope, current, screenPaths, name) {
    switch (scope) {
    case "every":
        return current;
    case "this":
        return hasOwn(screenPaths, name) ? screenPaths[name] : current;
    default:
        throw new Error("scope=" + JSON.stringify(scope) + " want=every|this");
    }
}

// The card the wallpaper view offers for the applied package NAME, from
// the catalog's ENTRIES, null when the catalog failed: `download` for a
// catalog install whose pinned archive has bytes and is not unpacked,
// `update` for one whose unpacked archive the index no longer pins, else
// null.
function wallpaperOffer(entries, name) {
    if (entries === null) return null;
    for (var i = 0; i < entries.length; i++) {
        var e = entries[i];
        if (e.name !== name) continue;
        if (!e.installed || e.imagery === null || !(e.imagery.size > 0)) return null;
        if (!e.imageryInstalled) return "download";
        return e.imageryUpdate ? "update" : null;
    }
    return null;
}

// The wallpaper view's cards for SOURCE, `theme` or `all`, from IMAGES,
// the list `images("all")` answered, packages in name order and then the
// user folder, the catalog's ENTRIES, null when it failed, and APPLIED,
// the applied package's name. `theme` is the applied package's images,
// then its download or update card; `all` is every image, packages first
// and the user folder last.
//
// An image card is { kind: "image", key, path, background, theme, name }:
// `key` is its path and `name` is null when the package gave it none. The
// offer card is { kind, key, path: null, background: null, theme, label }:
// `kind` and `key` `download` or `update`, `label` the line the card draws
// under its icon.
function wallpaperCards(images, entries, applied, source) {
    if (source !== "theme" && source !== "all") throw new Error("source=" + JSON.stringify(source) + " want=theme|all");
    var card = function (image) {
        return {
            kind: "image",
            key: image.path,
            path: image.path,
            background: image.background,
            theme: image.theme,
            name: image.name === undefined ? null : image.name
        };
    };
    if (source === "all") {
        var packaged = images.filter(function (i) { return i.theme !== null; });
        var user = images.filter(function (i) { return i.theme === null; });
        return packaged.concat(user).map(card);
    }
    var out = images.filter(function (i) { return i.theme === applied; }).map(card);
    var offer = wallpaperOffer(entries, applied);
    if (offer !== null) {
        out.push({
            kind: offer,
            key: offer,
            path: null,
            background: null,
            theme: applied,
            label: (offer === "download" ? "Download" : "Update") + " the wallpapers"
        });
    }
    return out;
}

// Whether CARD matches the wallpaper filter TEXT: image cards match their
// wallpaper name or file name, and an offer card matches only an empty
// filter.
function wallpaperMatches(card, text) {
    var needle = String(text).toLowerCase();
    if (needle === "") return true;
    if (card.kind !== "image") return false;
    var name = card.name === null ? "" : String(card.name);
    return name.toLowerCase().indexOf(needle) !== -1 || card.background.toLowerCase().indexOf(needle) !== -1;
}

// The name the wallpaper view shows under its rail for the selected CARD,
// null for none: an image's wallpaper name, and "" for an image its
// package names not and for an offer card, which names itself inside it.
function wallpaperName(card) {
    return card !== null && card.kind === "image" && card.name !== null ? String(card.name) : "";
}

function wallpaperShown(list, text) {
    return list.filter(function (card) { return wallpaperMatches(card, text); });
}

function wallpaperSelection(list, key) {
    for (var i = 0; i < list.length; i++)
        if (list[i].key === key) return i;
    return 0;
}

// The empty wallpaper view's state for SOURCE and APPLIED, which the last
// list's PACKAGES titles. A filter is
// the cause only when the source's unfiltered CARDS contain real images;
// hiding a download offer cannot make a missing wallpaper a filter miss.
function wallpaperEmpty(loaded, source, applied, cards, filter, packages) {
    if (!loaded) return { kind: "loading", iconName: "", text: "Loading wallpapers", actionText: "" };
    if (filter !== "" && cards.some(function (card) { return card.kind === "image"; }))
        return { kind: "no-matches", iconName: "search-x", text: "No wallpaper matches " + JSON.stringify(filter), actionText: "Clear filter" };
    return { kind: "no-wallpapers", iconName: "image-off", text: source === "theme" ? label(applied, packages) + " has no wallpapers" : "No wallpaper is installed", actionText: "" };
}

function applied(result) {
    return APPLIED_STATES.indexOf(result.state) !== -1;
}

// The line the browser shows after STEP, `install`, `apply`, `download` or
// `update` of package NAME, or `set` of the image file NAME, answered
// RESULT: "" for a step that did what it was asked, else what failed and
// why. A partial apply names the Themes panel, whose row for the package
// lists each application that did not take the theme.
// ThemeRunner and vgshell own these reason codes. This table gives every
// theme view the same user text, without publishing diagnostic fields.
var REASON_TEXT = [
    [/busy/, "VGS is still changing a theme. Wait until it is finished."],
    [/start-failed/, "VGS could not start this. Try again."],
    [/output-unreadable/, "VGS could not read the result. Check whether the change took effect before trying again."],
    [/unreadable/, "The theme files could not be read. Try again."],
    [/(?:redirect-)?not-https/, "VGS stopped this download because its address is not secure. Choose another theme or wallpaper."],
    [/launcher-missing/, "The setup window could not open, because the program xdg-terminal-exec is missing. Reinstall VGS to get it back."],
    [/sha256|checksum|\bsize\b|\bpin\b/, "The downloaded file is not the one VGS expected. Try the download again."],
    [/download|fetch|network|http/, "The download failed. Check your connection and try again."],
    [/unwritable|writing|permission/, "VGS could not save the theme files. Check folder permissions and try again."],
    [/wiring-conflict|selection-refused/, "VGS could not change the settings of the app. Check its settings and try again."],
    [/not-detected/, "VGS could not find the app. Check that it is installed, then apply the theme again."],
    [/not-found|absent|missing/, "The theme or image is missing. Choose another one."],
    [/name-mismatch/, "This theme is damaged: its name and its folder do not match. Choose another theme."],
    [/malformed|schema|json|invalid|archive|symlink|outside|unsafe/, "VGS cannot use this theme. Choose another one."]
];

function reasonText(reason) {
    for (var i = 0; i < REASON_TEXT.length; i++)
        if (REASON_TEXT[i][0].test(String(reason))) return REASON_TEXT[i][1];
    return "VGS could not tell why. Try again or choose another theme.";
}

// Opening a view asks the service for fresh lists, even after a failed read.
function listProblem(reason) {
    if (reason === "busy") return reasonText(reason);
    const cause = reason === "start-failed" ? "VGS could not start the check."
        : reason === "output-unreadable" ? "VGS could not read the result."
        : reason === "unreadable" ? "VGS could not read the files."
        : "VGS could not tell why.";
    return cause + " Close and reopen this view to try again.";
}

function appProblem(reason) {
    if (reason === "placeholder") return "VGS could not fill the app template. Check for a VGS update.";
    if (reason === "reload-failed") return "VGS could not reload the app. Reopen it to see the theme.";
    if (reason === "reload-refused") return "VGS refused the reload command. Reopen the app to see the theme.";
    if (reason === "reload-timeout") return "The app took too long to reload. Reopen it to see the theme.";
    if (reason === "unreadable") return "VGS could not read the app's settings. Check the file and apply the theme again.";
    if (reason === "unwritable") return "VGS could not save the app's settings. Check the file permissions and apply the theme again.";
    if (reason === "changed") return "The app's settings changed during the update. Check them and apply the theme again.";
    if (reason === "wiring-conflict" || reason === "selection-refused" || reason === "not-detected") return reasonText(reason);
    return "VGS could not tell why. Check the app settings and apply the theme again.";
}

function wallpaperProblem(reason) {
    if (reason === "no-backgrounds") return "This theme has no wallpapers. Choose a wallpaper in Wallpapers.";
    if (reason === "no-image") return "The download contains no images. Choose another wallpaper.";
    if (reason === "oversize") return "The download is too large. Choose another wallpaper.";
    if (reason === "not-applied") return "No theme is in use. Apply a theme and try again.";
    if (reason === "malformed-screen") return "VGS could not use that screen name. Choose another screen.";
    if (reason === "outside") return "This image is outside the available wallpaper folders. Choose another wallpaper.";
    if (reason === "not-an-image" || reason === "not-a-file" || reason === "symlink")
        return "VGS cannot use this file as a wallpaper. Choose another wallpaper.";
    if (reason === "absent" || reason === "missing" || reason === "not-found") return "The wallpaper is missing. Choose another one.";
    if (reason === "unreadable") return "VGS could not read the wallpaper files. Try again or choose another wallpaper.";
    if (reason === "unwritable") return "VGS could not save the wallpaper settings. Check folder permissions and try again.";
    if (reason === "malformed") return "VGS could not read the wallpaper settings. Check them before trying again.";
    if (reason === "changed") return "The theme or catalog changed during the download. Reopen Wallpapers and try again.";
    if (reason === "busy" || reason === "start-failed" || reason === "output-unreadable" || /sha256|checksum|size|pin|not-https|download|fetch|network|http/.test(reason))
        return reasonText(reason);
    return "VGS could not tell why. Try again or choose another wallpaper.";
}

function problem(step, name, result, packages) {
    switch (step) {
    case "install":
        if (result.reason === "exists") return "Could not install " + label(name, packages) + ". A theme folder already exists. Choose another theme.";
        return result.state === "ok" ? "" : "Could not install " + label(name, packages) + ". " + reasonText(result.reason);
    case "apply":
        if (result.state === "partial") return label(name, packages) + " is on, but some apps did not change. The Themes panel lists them. Check their settings and apply the theme again.";
        return applied(result) ? "" : "Could not apply " + label(name, packages) + ". " + reasonText(result.reason);
    case "download":
        return result.state === "ok" ? "" : "Could not download wallpapers for " + label(name, packages) + ". " + wallpaperProblem(result.reason);
    case "update":
        return result.state === "ok" ? "" : "Could not update wallpapers for " + label(name, packages) + ". " + wallpaperProblem(result.reason);
    case "set":
        return result.state === "ok" ? "" : "Could not set " + name + ". " + wallpaperProblem(result.reason);
    default:
        throw new Error("step=" + JSON.stringify(step));
    }
}

// The notice the service sends for apply RESULT of package NAME once the
// browser closed before it: null for an apply that did what it was asked,
// a warning that points to the Themes panel for a partial apply, or an
// error with the reason when the package is not applied.
function applyNotice(name, result, packages) {
    if (result.state === "partial")
        return { title: "Some apps did not take " + label(name, packages), message: "The Themes panel lists them. Check their settings and apply the theme again.", tone: "warning", icon: "palette" };
    if (applied(result)) return null;
    return { title: "Could not apply " + label(name, packages), message: reasonText(result.reason), tone: "danger", icon: "palette" };
}
