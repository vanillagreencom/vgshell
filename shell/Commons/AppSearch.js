.pragma library

// Search the same desktop entry fields in the dock grid and launcher.
function slugify(value) {
    return String(value).toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "item";
}

// One application row under `menuId`, from a desktop entry's fields. Its
// generic name and keywords are search aliases; app rows are never routes.
function appRow(menuId, entry) {
    var aliases = [];
    if (entry.genericName) aliases.push(entry.genericName);
    if (Array.isArray(entry.keywords)) aliases = aliases.concat(entry.keywords.filter(function (k) { return typeof k === "string" && k.length > 0; }));
    return {
        id: menuId + "." + slugify(entry.id),
        parent: menuId,
        kind: "app",
        icon: "",
        appIcon: entry.icon || "",
        appId: entry.id,
        label: entry.name || entry.id,
        title: "",
        target: "",
        description: entry.genericName || entry.comment || "",
        run: [],
        provider: "",
        aliases: aliases,
        requires: [],
        reason: "",
        tui: "",
        tuiGroup: "",
        tuiKey: "",
        shortcut: "",
        order: 0
    };
}

function searchableToken(value) {
    return String(value || "").replace(/[._-]+/g, " ");
}

function nameSearchText(entry) {
    var leaf = entry.id.split(".").pop();
    var aliases = entry.aliases.map(searchableToken).join(" ");
    return [entry.label, searchableToken(leaf), aliases].join(" ").toLowerCase();
}

function termInSearchWords(term, text) {
    return String(text || "").toLowerCase().split(/\s+/).indexOf(term) !== -1;
}

function descriptionTextMatches(query, text) {
    var terms = String(query || "").toLowerCase().trim().split(/\s+/);
    for (var i = 0; i < terms.length; i++)
        if (terms[i] && !termInSearchWords(terms[i], text)) return false;
    return true;
}

// Every term of the query appears in the row's name, id leaf or aliases,
// or as a whole word of its description.
function matchesQuery(entry, query) {
    if (entry.id === "root") return false;
    var nameText = nameSearchText(entry);
    var descriptionText = entry.description.toLowerCase();
    var terms = String(query || "").toLowerCase().trim().split(/\s+/);
    for (var i = 0; i < terms.length; i++) {
        if (!terms[i]) continue;
        if (nameText.indexOf(terms[i]) >= 0) continue;
        if (termInSearchWords(terms[i], descriptionText)) continue;
        return false;
    }
    return true;
}

// The launcher adds menu depth and file order to this tier. All grid
// entries have the same depth and apps carry no file order.
function matchTier(entry, query) {
    var needle = String(query || "").toLowerCase().trim();
    var label = entry.label.toLowerCase();
    var score = 80;
    if (label === needle) score = entry.parent === "root" ? 2 : 0;
    // An installed app whose name holds the query as a whole word ("zen"
    // for Zen Browser) beats an exact menu label.
    else if (entry.kind === "app" && label.split(/\s+/).indexOf(needle) >= 0) score = 0;
    else if (label.indexOf(needle) === 0) score = 10;
    else if (label.indexOf(needle) >= 0) score = 30;
    else if (nameSearchText(entry).indexOf(needle) >= 0) score = 40;
    else if (descriptionTextMatches(needle, entry.description.toLowerCase())) score = 60;
    if (entry.kind === "menu" || entry.kind === "link") score -= 2;
    // App rows come last in file order, so they would lose every tie;
    // they outrank an equal match inside their tier instead.
    if (entry.kind === "app") score -= 5;
    return score;
}

function bySearch(a, b) {
    if (a.score !== b.score) return a.score - b.score;
    return a.path.toLowerCase().localeCompare(b.path.toLowerCase()) || (a.itemId < b.itemId ? -1 : a.itemId > b.itemId ? 1 : 0);
}

function byLabel(a, b) {
    var x = a.label.toLowerCase(), y = b.label.toLowerCase();
    return x < y ? -1 : x > y ? 1 : (a.itemId < b.itemId ? -1 : a.itemId > b.itemId ? 1 : 0);
}

// In the grid the only varying part of the launcher path is the label.
function results(apps, query) {
    var needle = query.trim();
    var rows = [];
    for (var i = 0; i < apps.length; i++) {
        var entry = appRow("apps", apps[i]);
        if (needle && !matchesQuery(entry, needle)) continue;
        rows.push({
            appId: entry.appId, appIcon: entry.appIcon, label: entry.label,
            itemId: entry.id, path: entry.label, score: needle ? matchTier(entry, needle) : 0
        });
    }
    return rows.sort(needle ? bySearch : byLabel);
}
