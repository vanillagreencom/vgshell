#!/usr/bin/env node
// The package-manager table, shell/Core/PackageManagers.js (D034). Every
// expected value below was written by hand from the managers' own argv,
// never read from the table.
//
// - The shipped table is judged: unique ids, known roles and placeholders,
//   no step names an elevation command, and no pacman-family step refreshes
//   the databases without upgrading (`-Sy` alone).
// - Detection runs over os-release texts and sets of commands on PATH.
// - Plans pin each manager's argv for install, remove and upgrade, and the
//   pickers each manager's list and preview queries; a preview word holds
//   no fzf placeholder. The elevation commands, their order and the choice
//   a run makes over them are pinned; bin/vgshell-pkg's `run` and pickers are
//   scripts/test-vgshell-pkg-run.sh's.
// - packageFor picks a requirement's package for a detected system, and
//   installGroups groups the picks by manager with the arguments
//   `vgshell pkg run install` takes for each.
// - Each update parser reads the canned outputs under scripts/fixtures/pkg/
//   and inline odd lines; each manager's update query and the meaning of
//   its exit statuses are pinned. No row touches the network.
// - The owner and installed queries pin each manager's argv and read each
//   manager's output, written from its documentation, into a name or a
//   version; the removable query pins its dry-run argv.
//
// The controls at the end edit a copy of the table, one rule at a time,
// and require this suite to fail on each copy.
"use strict";
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");
const { TABLE, FIXTURES } = require("./vgshell-pkg-shared.js");
const ELEVATORS = ["sudo", "doas", "run0", "pkexec", "su"];
const PLACEHOLDERS = ["{bin}", "{names}", "{names@latest}", "{name}", "{path}", "{pkg}", "{fetched}", "{fetchedSig}", "{file}", "{sig}", "{key}", "{dir}", "{sigDir}", "{filename}", "{sigName}", "{older}"];
const NAMED = ["install", "reinstall", "update", "remove"];
const EXIT_MEANINGS = ["updates", "none", "rows", "unused"];

// The table's own defects, one string each; empty for a sound table.
function tableErrors(t) {
    const errors = [];
    if (JSON.stringify(t.managerRow("apt").engineArchive) !== JSON.stringify(["install", "--"])) errors.push("apt engine archive argv");
    if (t.managerRow("nix").engineArchive !== undefined) errors.push("Nix engine archive action");
    const ids = t.MANAGERS.map(row => row.id);
    if (t.MANAGERS.length < 7) errors.push("table: fewer than seven managers; the loader read no table");
    if (new Set(ids).size !== ids.length) errors.push("ids: not unique");
    for (const row of t.MANAGERS) {
        const where = "manager " + row.id;
        if (!["primary", "overlay", "source"].includes(row.role)) errors.push(where + ": role " + row.role);
        if ((row.role === "primary") !== (row.family.length > 0)) errors.push(where + ": a family belongs to a primary alone");
        if (row.requires !== null && !t.MANAGERS.some(o => o.id === row.requires && o.role === "primary")) errors.push(where + ": requires names no primary");
        if (row.binaries.length === 0) errors.push(where + ": no binary");
        const pacmanFamily = row.binaries.some(b => ["pacman", "paru", "yay"].includes(b));
        const templates = [];
        for (const action of t.ACTIONS) if (row[action] !== null) for (const step of row[action]) templates.push([action, step]);
        for (const query of t.QUERIES) {
            if (row[query] === null) continue;
            templates.push([query, row[query].argv]);
            if (query !== "removable" && row[query].roots !== true && Object.prototype.toString.call(row[query].read) !== "[object RegExp]") errors.push(where + " " + query + ": read is no pattern");
            if (query !== "owner" && row[query].roots === true) errors.push(where + " " + query + ": roots belongs to the owner query");
        }
        for (const action of ["install", "remove"]) {
            const spec = row.picker[action];
            if (spec === null) continue;
            templates.push(["list", spec.list], ["preview", spec.preview]);
            // fzf substitutes every brace expression in a preview string, so
            // a preview word that is no placeholder the table fills holds none.
            for (const token of spec.preview) if (!PLACEHOLDERS.includes(token) && /[{}]/.test(token)) errors.push(where + " picker " + action + ": brace in preview word " + token);
        }
        if (row.files !== undefined) for (const step of row.files.steps.concat(row.files.prune)) templates.push(["files", step]);
        if (row.check !== null && (!Array.isArray(row.check) || row.check.length === 0)) errors.push(where + ": check is neither null nor a list of queries");
        else if (row.check !== null) row.check.forEach((c, i) => {
            const at = where + " check " + i;
            templates.push(["check", c.argv]);
            if (c.binary !== null && !row.binaries.includes(c.binary)) errors.push(at + ": binary " + c.binary + " is not one of the row's");
            if (!Object.prototype.hasOwnProperty.call(t.PARSERS, c.parser)) errors.push(at + ": parser " + c.parser);
            if (!Number.isInteger(c.timeout) || c.timeout <= 0) errors.push(at + ": timeout " + c.timeout);
            if (Object.keys(c.exits).length === 0) errors.push(at + ": no exit status");
            for (const [code, meaning] of Object.entries(c.exits))
                if (!/^[0-9]+$/.test(code) || !EXIT_MEANINGS.includes(meaning)) errors.push(at + ": exit " + code + "=" + meaning);
        });
        for (const [action, step] of templates) {
            if (step.length === 0) errors.push(where + " " + action + ": empty step");
            for (const token of step) {
                if (token.startsWith("{") && !PLACEHOLDERS.includes(token)) errors.push(where + " " + action + ": placeholder " + token);
                if (ELEVATORS.includes(token)) errors.push(where + " " + action + ": elevation command " + token);
                if (pacmanFamily && /^-[A-Za-z]*S[A-Za-z]*$/.test(token) && token.includes("y") && !token.includes("u"))
                    errors.push(where + " " + action + ": partial upgrade " + token);
            }
            const names = step.filter(token => token === "{names}" || token === "{names@latest}").length;
            if (NAMED.includes(action)) { if (names > 1) errors.push(where + " " + action + ": {names} twice"); }
            else if (names > 0) errors.push(where + " " + action + ": {names} outside install, update and remove");
            if (step.includes("{names@latest}") && action !== "update") errors.push(where + " " + action + ": {names@latest} belongs to an update");
            if (step.includes("{path}") !== (action === "owner" && row.owner.roots !== true)) errors.push(where + " " + action + ": {path} belongs to the owner query");
            if (step.includes("{name}") !== (action === "installed" || action === "removable" || action === "preview")) errors.push(where + " " + action + ": {name} belongs to the installed and removable queries and a picker's preview");
        }
        for (const action of NAMED)
            if (row[action] !== null && !row[action].some(step => step.includes("{names}") || step.includes("{names@latest}"))) errors.push(where + " " + action + ": no step takes the names");
        // PluginLogic.noticeView offers an update wherever a group installs.
        if ((row.install === null) !== (row.update === null)) errors.push(where + ": update steps belong to a row with install steps, and to no other");
    }
    return errors;
}

// Debian 14's os-release, as docker.io/library/debian:forky holds it.
const DEBIAN_14 = "PRETTY_NAME=\"Debian GNU/Linux forky/sid\"\nNAME=\"Debian GNU/Linux\"\nVERSION_CODENAME=forky\nID=debian\n";

// Detection rows: name, os-release text, the commands on PATH, the answer.
const pacman = { id: "pacman", binary: "pacman" };
const DETECT_ROWS = [
    ["Arch with paru, flatpak and mise", "NAME=\"Arch Linux\"\nID=arch\n", ["pacman", "paru", "flatpak", "mise"],
        { primary: pacman, overlays: [{ id: "aur", binary: "paru" }, { id: "verified-file", binary: "pacman" }, { id: "flatpak", binary: "flatpak" }], sources: [{ id: "mise", binary: "mise" }] }],
    ["an Arch derivative through ID_LIKE, with yay", "ID=cachyos\nID_LIKE=arch\n", ["pacman", "yay"],
        { primary: pacman, overlays: [{ id: "aur", binary: "yay" }, { id: "verified-file", binary: "pacman" }], sources: [] }],
    ["paru is preferred to yay", "ID=endeavouros\nID_LIKE=arch\n", ["pacman", "yay", "paru"],
        { primary: pacman, overlays: [{ id: "aur", binary: "paru" }, { id: "verified-file", binary: "pacman" }], sources: [] }],
    ["Debian 14", DEBIAN_14, ["apt-get", "flatpak"],
        { primary: { id: "apt", binary: "apt-get" }, overlays: [{ id: "deb-file", binary: "apt-get" }, { id: "flatpak", binary: "flatpak" }], sources: [] }],
    ["Debian 13 has no primary", "ID=debian\nVERSION_ID=\"13\"\nVERSION_CODENAME=trixie\n", ["apt-get", "flatpak"],
        { primary: null, overlays: [{ id: "flatpak", binary: "flatpak" }], sources: [] }],
    ["Debian with no release field has no primary", "ID=debian\n", ["apt-get"], { primary: null, overlays: [], sources: [] }],
    ["Ubuntu has no primary", "ID=ubuntu\nID_LIKE=debian\nVERSION_ID=\"26.04\"\nVERSION_CODENAME=resolute\n", ["apt-get"], { primary: null, overlays: [], sources: [] }],
    ["a derivative of Debian 14 has no primary", "ID=acme\nID_LIKE=\"other debian\"\nVERSION_CODENAME=forky\n", ["apt-get"], { primary: null, overlays: [], sources: [] }],
    ["Fedora prefers dnf5; an AUR helper without pacman is no overlay", "ID=fedora\n", ["dnf5", "dnf", "paru"],
        { primary: { id: "dnf", binary: "dnf5" }, overlays: [{ id: "rpm-file", binary: "dnf5" }], sources: [] }],
    ["a Fedora derivative with dnf alone", "ID=\"rocky\"\nID_LIKE=\"rhel centos fedora\"\n", ["dnf"],
        { primary: { id: "dnf", binary: "dnf" }, overlays: [{ id: "rpm-file", binary: "dnf" }], sources: [] }],
    ["NixOS", "ID=nixos\n", ["nix"], { primary: { id: "nix", binary: "nix" }, overlays: [], sources: [] }],
    ["a binary alone makes no primary", "ID=arch\n", ["apt-get"], { primary: null, overlays: [], sources: [] }],
    ["no os-release keeps overlays and sources", "", ["pacman", "paru", "flatpak", "mise"],
        { primary: null, overlays: [{ id: "flatpak", binary: "flatpak" }], sources: [{ id: "mise", binary: "mise" }] }],
    ["an unknown family has no primary", "ID=opensuse-tumbleweed\nID_LIKE=\"opensuse suse\"\n", ["zypper"], { primary: null, overlays: [], sources: [] }],
    ["a single-quoted ID", "ID='arch'\n", ["pacman"], { primary: pacman, overlays: [{ id: "verified-file", binary: "pacman" }], sources: [] }],
    ["the last assignment wins; a comment assigns nothing", "# ID=fedora\nID=debian\nID=arch\n", ["pacman", "apt-get"], { primary: pacman, overlays: [{ id: "verified-file", binary: "pacman" }], sources: [] }],
    ["a CRLF file", "ID=arch\r\nNAME=x\r\n", ["pacman"], { primary: pacman, overlays: [{ id: "verified-file", binary: "pacman" }], sources: [] }]
];

// os-release identifier rows: name, text, the identifiers in order.
const ID_ROWS = [
    ["ID then each ID_LIKE token", "ID=a\nID_LIKE=\"b  c\"\n", ["a", "b", "c"]],
    ["an escaped quote inside double quotes", "ID=\"a\\\"b\"\n", ["a\"b"]],
    ["ID_LIKE without ID", "ID_LIKE=arch\n", ["arch"]],
    ["an empty file", "", []]
];

// Plan rows: name, manager, action, names, the commands on PATH, and the
// plan's binary, elevate and steps, or the refusal's first line.
const PLAN_ROWS = [
    ["pacman install", "pacman", "install", ["gum", "fzf"], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-S", "--needed", "--", "gum", "fzf"]] }],
    ["pacman update takes the install step, which skips only an up-to-date target", "pacman", "update", ["gum"], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-S", "--needed", "--", "gum"]] }],
    ["pacman reinstalls an installed package", "pacman", "reinstall", ["vgshell"], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-S", "--", "vgshell"]] }],
    ["aur paru reinstalls an installed package", "aur", "reinstall", ["vgshell"], ["paru", "yay"], { binary: "paru", elevate: false, steps: [["paru", "-S", "--", "vgshell"]] }],
    ["aur yay reinstalls an installed package", "aur", "reinstall", ["vgshell"], ["yay"], { binary: "yay", elevate: false, steps: [["yay", "-S", "--", "vgshell"]] }],
    ["apt reinstalls an installed package", "apt", "reinstall", ["vgshell"], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "install", "--reinstall", "vgshell"]] }],
    ["dnf5 reinstalls an installed package", "dnf", "reinstall", ["vgshell"], ["dnf5", "dnf"], { binary: "dnf5", elevate: true, steps: [["dnf5", "reinstall", "vgshell"]] }],
    ["dnf reinstalls an installed package", "dnf", "reinstall", ["vgshell"], ["dnf"], { binary: "dnf", elevate: true, steps: [["dnf", "reinstall", "vgshell"]] }],
    ["nix reinstall is unsupported", "nix", "reinstall", ["vgshell"], ["nix"], "manager=nix action=reinstall reason=unsupported"],
    ["flatpak reinstall is unsupported", "flatpak", "reinstall", ["vgshell"], ["flatpak"], "manager=flatpak action=reinstall reason=unsupported"],
    ["mise reinstall is unsupported", "mise", "reinstall", ["vgshell"], ["mise"], "manager=mise action=reinstall reason=unsupported"],
    ["pacman remove", "pacman", "remove", ["gum"], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-Rns", "--", "gum"]] }],
    ["pacman upgrade is a full -Syu", "pacman", "upgrade", [], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-Syu"]] }],
    ["aur install through paru", "aur", "install", ["gum-bin"], ["paru", "yay"], { binary: "paru", elevate: false, steps: [["paru", "-S", "--needed", "--", "gum-bin"]] }],
    ["aur install through yay", "aur", "install", ["gum-bin"], ["yay"], { binary: "yay", elevate: false, steps: [["yay", "-S", "--needed", "--", "gum-bin"]] }],
    ["aur update", "aur", "update", ["gum-bin"], ["paru"], { binary: "paru", elevate: false, steps: [["paru", "-S", "--needed", "--", "gum-bin"]] }],
    ["aur remove", "aur", "remove", ["gum-bin"], ["paru"], { binary: "paru", elevate: false, steps: [["paru", "-Rns", "--", "gum-bin"]] }],
    ["aur upgrade", "aur", "upgrade", [], ["paru"], { binary: "paru", elevate: false, steps: [["paru", "-Sua"]] }],
    ["apt install", "apt", "install", ["gum"], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "install", "gum"]] }],
    ["apt update of a package is its install", "apt", "update", ["gum"], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "install", "gum"]] }],
    ["apt remove", "apt", "remove", ["gum"], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "remove", "gum"]] }],
    ["apt upgrade refreshes, then upgrades", "apt", "upgrade", [], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "update"], ["apt-get", "full-upgrade"]] }],
    ["dnf install through dnf5", "dnf", "install", ["gum"], ["dnf5", "dnf"], { binary: "dnf5", elevate: true, steps: [["dnf5", "install", "gum"]] }],
    ["dnf update upgrades the named package", "dnf", "update", ["gum"], ["dnf"], { binary: "dnf", elevate: true, steps: [["dnf", "upgrade", "gum"]] }],
    ["dnf remove through dnf", "dnf", "remove", ["gum"], ["dnf"], { binary: "dnf", elevate: true, steps: [["dnf", "remove", "gum"]] }],
    ["dnf upgrade", "dnf", "upgrade", [], ["dnf"], { binary: "dnf", elevate: true, steps: [["dnf", "upgrade"]] }],
    ["flatpak install", "flatpak", "install", ["org.gnome.Loupe"], ["flatpak"], { binary: "flatpak", elevate: false, steps: [["flatpak", "install", "org.gnome.Loupe"]] }],
    ["flatpak update of one ref", "flatpak", "update", ["org.gnome.Loupe"], ["flatpak"], { binary: "flatpak", elevate: false, steps: [["flatpak", "update", "org.gnome.Loupe"]] }],
    ["flatpak remove", "flatpak", "remove", ["org.gnome.Loupe"], ["flatpak"], { binary: "flatpak", elevate: false, steps: [["flatpak", "uninstall", "org.gnome.Loupe"]] }],
    ["flatpak upgrade", "flatpak", "upgrade", [], ["flatpak"], { binary: "flatpak", elevate: false, steps: [["flatpak", "update"]] }],
    ["mise install", "mise", "install", ["npm:@anthropic-ai/claude-code"], ["mise"], { binary: "mise", elevate: false, steps: [["mise", "use", "--global", "npm:@anthropic-ai/claude-code"]] }],
    ["mise update names the latest version of each tool and waives the release-age cooldown", "mise", "update", ["pi", "npm:agent-browser"], ["mise"], { binary: "mise", elevate: false, steps: [["env", "MISE_MINIMUM_RELEASE_AGE=0", "mise", "use", "--global", "pi@latest", "npm:agent-browser@latest"]] }],
    ["mise remove", "mise", "remove", ["node"], ["mise"], { binary: "mise", elevate: false, steps: [["mise", "unuse", "--global", "node"]] }],
    ["mise upgrade waives the release-age cooldown", "mise", "upgrade", [], ["mise"], { binary: "mise", elevate: false, steps: [["env", "MISE_MINIMUM_RELEASE_AGE=0", "mise", "upgrade"]] }],
    ["nix install is unsupported", "nix", "install", ["gum"], ["nix"], "manager=nix action=install reason=unsupported"],
    ["nix update is unsupported", "nix", "update", ["gum"], ["nix"], "manager=nix action=update reason=unsupported"],
    ["nix remove is unsupported", "nix", "remove", ["gum"], ["nix"], "manager=nix action=remove reason=unsupported"],
    ["nix upgrade is unsupported", "nix", "upgrade", [], ["nix"], "manager=nix action=upgrade reason=unsupported"],
    ["a verified file installs with -U", "verified-file", "install", ["/c/gliff-1-1-x86_64.pkg.tar.zst"], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-U", "--needed", "--", "/c/gliff-1-1-x86_64.pkg.tar.zst"]] }],
    ["a verified file updates with -U", "verified-file", "update", ["/c/gliff-1-1-x86_64.pkg.tar.zst"], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-U", "--needed", "--", "/c/gliff-1-1-x86_64.pkg.tar.zst"]] }],
    ["a verified-file upgrade names -U for its plan", "verified-file", "upgrade", [], ["pacman"], { binary: "pacman", elevate: true, steps: [["pacman", "-U", "--needed", "--"]] }],
    ...["reinstall", "remove"].map(action => ["verified-file " + action + " is unsupported", "verified-file", action, ["gliff"], ["pacman"], "manager=verified-file action=" + action + " reason=unsupported"]),
    // apt-get(8) reads an argument holding a slash as a package file; dnf(8)
    // installs and upgrades a local package file by its path.
    ["a release deb installs through apt-get", "deb-file", "install", ["/c/kendex_1.30.0_amd64.deb"], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "install", "/c/kendex_1.30.0_amd64.deb"]] }],
    ["a release deb updates through apt-get install", "deb-file", "update", ["/c/kendex_1.30.0_amd64.deb"], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "install", "/c/kendex_1.30.0_amd64.deb"]] }],
    ["a deb-file upgrade names apt-get install for its plan", "deb-file", "upgrade", [], ["apt-get"], { binary: "apt-get", elevate: true, steps: [["apt-get", "install"]] }],
    ["a release rpm installs through dnf5", "rpm-file", "install", ["/c/kendex-1.30.0-1.x86_64.rpm"], ["dnf5", "dnf"], { binary: "dnf5", elevate: true, steps: [["dnf5", "install", "/c/kendex-1.30.0-1.x86_64.rpm"]] }],
    ["a release rpm updates through dnf upgrade", "rpm-file", "update", ["/c/kendex-1.30.0-1.x86_64.rpm"], ["dnf"], { binary: "dnf", elevate: true, steps: [["dnf", "upgrade", "/c/kendex-1.30.0-1.x86_64.rpm"]] }],
    ["an rpm-file upgrade names dnf upgrade for its plan", "rpm-file", "upgrade", [], ["dnf5"], { binary: "dnf5", elevate: true, steps: [["dnf5", "upgrade"]] }],
    ...["deb-file", "rpm-file"].flatMap(manager => ["reinstall", "remove"].map(action => [manager + " " + action + " is unsupported", manager, action, ["kendex"], ["apt-get", "dnf5"], "manager=" + manager + " action=" + action + " reason=unsupported"])),
    ["an unknown manager", "zypper", "install", ["gum"], ["zypper"], "manager=zypper reason=unknown"],
    ["a manager whose binary is absent", "dnf", "install", ["gum"], [], "manager=dnf reason=absent binaries=dnf5,dnf"],
    ["a name that starts with a dash", "pacman", "install", ["-Sy"], ["pacman"], "name=\"-Sy\" reason=grammar"],
    ["a name with a space", "pacman", "install", ["gum fzf"], ["pacman"], "name=\"gum fzf\" reason=grammar"],
    ["an empty name", "pacman", "install", [""], ["pacman"], "name=\"\" reason=grammar"],
    ["a name past 256 characters", "pacman", "install", ["a".repeat(257)], ["pacman"], "name=\"" + "a".repeat(257) + "\" reason=grammar"]
];

// Upgrade rows that keep packages out: name, manager, the packages kept
// out, the commands on PATH, and the plan's steps or the refusal. Every
// manager with upgrade steps and no row here must refuse a kept package
// (verifyTable reads the managers from the table).
const IGNORE_ROWS = [
    ["pacman keeps two packages out of -Syu", "pacman", ["foo", "bar"], ["pacman"], [["pacman", "-Syu", "--ignore", "foo", "--ignore", "bar"]]],
    ["paru keeps an AUR package out of -Sua", "aur", ["tool-bin"], ["paru"], [["paru", "-Sua", "--ignore", "tool-bin"]]],
    ["yay keeps an AUR package out of -Sua", "aur", ["tool-bin"], ["yay"], [["yay", "-Sua", "--ignore", "tool-bin"]]],
    ["no package kept out leaves the upgrade as it is", "pacman", [], ["pacman"], [["pacman", "-Syu"]]],
    ["a kept package that starts with a dash", "pacman", ["-Sy"], ["pacman"], "name=\"-Sy\" reason=grammar"],
    ["apt keeps no package out", "apt", ["foo"], ["apt-get"], "manager=apt option=ignore reason=unsupported"]
];

// planOwed rows: name, manager, the missing packages, the outdated ones,
// the commands on PATH, and the plan's steps or the refusal. A row whose
// install and update steps are the same takes both lists in one step; any
// other installs first, then updates.
const OWED_ROWS = [
    ["pacman installs and updates in one step", "pacman", ["gum"], ["pi"], ["pacman"], [["pacman", "-S", "--needed", "--", "pi", "gum"]]],
    ["paru installs and updates in one step", "aur", ["gum-git"], ["pi-bin"], ["paru"], [["paru", "-S", "--needed", "--", "pi-bin", "gum-git"]]],
    ["dnf installs, then upgrades", "dnf", ["gum"], ["pi"], ["dnf"], [["dnf", "install", "gum"], ["dnf", "upgrade", "pi"]]],
    ["mise installs, then names the latest version of the outdated tool", "mise", ["node"], ["pi"], ["mise"], [["mise", "use", "--global", "node"], ["env", "MISE_MINIMUM_RELEASE_AGE=0", "mise", "use", "--global", "pi@latest"]]],
    ["nix plans neither", "nix", ["gum"], ["pi"], ["nix"], "manager=nix action=install reason=unsupported"],
    ["an unknown manager", "zypper", ["gum"], ["pi"], ["zypper"], "manager=zypper reason=unknown"],
    ["a missing name that starts with a dash", "pacman", ["-Sy"], ["pi"], ["pacman"], "name=\"-Sy\" reason=grammar"],
    ["an outdated name that starts with a dash, after an install step", "dnf", ["gum"], ["-y"], ["dnf"], "name=\"-y\" reason=grammar"]
];

// pickerFor rows: name, manager, action, the commands on PATH, `{ list,
// preview }` or the refusal.
const PICKER_ROWS = [
    ["pacman install lists the sync databases", "pacman", "install", ["pacman"], { list: ["pacman", "-Slq"], preview: ["pacman", "-Sii", "{name}"] }],
    ["pacman remove lists the explicit packages", "pacman", "remove", ["pacman"], { list: ["pacman", "-Qqe"], preview: ["pacman", "-Qi", "{name}"] }],
    ["aur install through the helper", "aur", "install", ["yay"], { list: ["yay", "-Slqa"], preview: ["yay", "-Siia", "{name}"] }],
    ["aur remove is pacman's", "aur", "remove", ["paru"], "manager=aur picker=remove reason=unsupported"],
    ["apt install", "apt", "install", ["apt-get"], { list: ["apt-cache", "pkgnames"], preview: ["apt-cache", "show", "{name}"] }],
    ["apt remove lists the manual packages", "apt", "remove", ["apt-get"], { list: ["apt-mark", "showmanual"], preview: ["dpkg", "-s", "{name}"] }],
    ["dnf install", "dnf", "install", ["dnf5"], { list: ["dnf5", "-q", "repoquery", "--available", "--queryformat", "%{name}\\n"], preview: ["dnf5", "info", "{name}"] }],
    ["dnf remove lists the user's packages", "dnf", "remove", ["dnf"], { list: ["dnf", "-q", "repoquery", "--userinstalled", "--queryformat", "%{name}\\n"], preview: ["rpm", "-qi", "{name}"] }],
    ["flatpak offers no picker", "flatpak", "install", ["flatpak"], "manager=flatpak picker=install reason=unsupported"],
    ["an absent manager", "pacman", "install", [], "manager=pacman reason=absent binaries=pacman"]
];

// elevator rows: name, packages.elevate or undefined, the commands on PATH,
// `{ ok: true, command }` or the refusal.
const ELEVATOR_ROWS = [
    ["sudo first", undefined, ["run0", "doas", "sudo"], "sudo"],
    ["doas without sudo", undefined, ["run0", "doas"], "doas"],
    ["run0 alone", undefined, ["run0"], "run0"],
    ["none found", undefined, ["pkexec", "su"], "elevate=none candidates=sudo,doas,run0"],
    ["the configured command over sudo", "run0", ["sudo", "run0"], "run0"],
    ["a configured command that is absent", "doas", ["sudo"], "elevate=doas reason=absent source=packages.elevate"]
];

// packageFor rows: name, a requirement's packages, detect's answer, the pick.
const PACMAN = { id: "pacman", binary: "pacman" };
const PARU = { id: "aur", binary: "paru" };
const MISE = { id: "mise", binary: "mise" };
const PACKAGE_FOR_ROWS = [
    ["the primary's package wins over an overlay's", { aur: "gum-bin", pacman: "gum" }, { primary: PACMAN, overlays: [PARU], sources: [] }, { manager: "pacman", name: "gum" }],
    ["an overlay serves what the primary does not map", { aur: "vsys" }, { primary: PACMAN, overlays: [PARU], sources: [] }, { manager: "aur", name: "vsys" }],
    ["an overlay wins over a source", { mise: "node", aur: "nodejs-bin" }, { primary: PACMAN, overlays: [PARU], sources: [MISE] }, { manager: "aur", name: "nodejs-bin" }],
    ["a source serves last", { mise: "node" }, { primary: PACMAN, overlays: [], sources: [MISE] }, { manager: "mise", name: "node" }],
    ["an overlay serves a system with no primary", { flatpak: "org.gnome.Loupe" }, { primary: null, overlays: [{ id: "flatpak", binary: "flatpak" }], sources: [] }, { manager: "flatpak", name: "org.gnome.Loupe" }],
    ["a source holding the command wins over the first listed manager", { pacman: "agent-browser-bin", mise: "npm:agent-browser" }, { primary: PACMAN, overlays: [PARU], sources: [MISE] }, { manager: "mise", name: "npm:agent-browser" }, { path: "/home/method/.local/bin/agent-browser", owners: { pacman: null, mise: "npm:agent-browser" } }],
    ["a holder with another package name does not win", { pacman: "agent-browser-bin", mise: "npm:agent-browser" }, { primary: PACMAN, overlays: [PARU], sources: [MISE] }, { manager: "pacman", name: "agent-browser-bin" }, { path: "/home/method/.local/bin/agent-browser", owners: { pacman: null, mise: "other-tool" } }],
    ["an AUR package holding the command wins over the primary", { pacman: "tool", aur: "tool-bin" }, { primary: PACMAN, overlays: [PARU], sources: [] }, { manager: "aur", name: "tool-bin" }, { path: "/usr/bin/tool", owners: { pacman: null, aur: "tool-bin" } }],
    ["a command no listed manager holds keeps the first listed package", { pacman: "tool", mise: "tool" }, { primary: PACMAN, overlays: [], sources: [MISE] }, { manager: "pacman", name: "tool" }, { path: "/opt/tool/bin/tool", owners: { pacman: null, mise: null } }],
    ["no present manager is mapped", { apt: "gum", dnf: "gum" }, { primary: PACMAN, overlays: [PARU], sources: [] }, null],
    ["no package is mapped at all", {}, { primary: PACMAN, overlays: [], sources: [] }, null]
];

// installGroups rows: name, the rows' packages, detect's answer, the picks
// as manager/name or null, then each group as [manager, primary, names,
// installs, the arguments after `vgshell pkg run install` or null].
const NIX = { id: "nix", binary: "nix" };
const FLATPAK = { id: "flatpak", binary: "flatpak" };
const INSTALL_GROUP_ROWS = [
    ["one primary package", [{ pacman: "gum" }], { primary: PACMAN, overlays: [PARU], sources: [] },
        ["pacman/gum"], [["pacman", true, ["gum"], true, ["gum"]]]],
    ["an overlay's install names its manager, after the primary's", [{ aur: "vsys" }, { pacman: "gum" }], { primary: PACMAN, overlays: [PARU], sources: [] },
        ["aur/vsys", "pacman/gum"], [["pacman", true, ["gum"], true, ["gum"]], ["aur", false, ["vsys"], true, ["--manager", "aur", "vsys"]]]],
    ["a package two commands share is installed once", [{ pacman: "coreutils" }, { pacman: "coreutils" }, { pacman: "gum" }], { primary: PACMAN, overlays: [], sources: [] },
        ["pacman/coreutils", "pacman/coreutils", "pacman/gum"], [["pacman", true, ["coreutils", "gum"], true, ["coreutils", "gum"]]]],
    ["a source comes after the overlays", [{ mise: "node" }, { aur: "vsys" }], { primary: PACMAN, overlays: [PARU], sources: [MISE] },
        ["mise/node", "aur/vsys"], [["aur", false, ["vsys"], true, ["--manager", "aur", "vsys"]], ["mise", false, ["node"], true, ["--manager", "mise", "node"]]]],
    ["a held source updates through its own manager", [{ pacman: "agent-browser-bin", mise: "npm:agent-browser" }], { primary: PACMAN, overlays: [PARU], sources: [MISE], holders: { "agent-browser": { path: "/home/method/.local/bin/agent-browser", owners: { pacman: null, mise: "npm:agent-browser" } } } },
        ["mise/npm:agent-browser"], [["mise", false, ["npm:agent-browser"], true, ["--manager", "mise", "npm:agent-browser"]]], ["agent-browser"]],
    ["a held AUR package updates through the overlay", [{ pacman: "vgs-smoke-old-pkg", aur: "vgs-smoke-old-aur" }], { primary: PACMAN, overlays: [PARU], sources: [], holders: { "vgs-smoke-old": { path: "/usr/bin/vgs-smoke-old", owners: { pacman: null, aur: "vgs-smoke-old-aur" } } } },
        ["aur/vgs-smoke-old-aur"], [["aur", false, ["vgs-smoke-old-aur"], true, ["--manager", "aur", "vgs-smoke-old-aur"]]], ["vgs-smoke-old"]],
    ["a row no present manager maps is picked by none", [{ apt: "gum" }, { pacman: "fzf" }], { primary: PACMAN, overlays: [], sources: [] },
        [null, "pacman/fzf"], [["pacman", true, ["fzf"], true, ["fzf"]]]],
    ["nix installs nothing through vgshell", [{ nix: "gum" }, { flatpak: "org.flat" }], { primary: NIX, overlays: [FLATPAK], sources: [] },
        ["nix/gum", "flatpak/org.flat"], [["nix", true, ["gum"], false, null], ["flatpak", false, ["org.flat"], true, ["--manager", "flatpak", "org.flat"]]]],
    ["no row", [], { primary: PACMAN, overlays: [], sources: [] }, [], []]
];

// Parser rows: name, parser, the text (a string, or { fixture } under
// scripts/fixtures/pkg/), and the packages as [name, old, new] or the
// parser's error. Fixture origins: checkupdates, paru and mise were captured
// from the real commands on CachyOS on 2026-09-28; the others are written
// from the format each tool's own source prints: yay print.go
// printUpdateList and text FormatAgeTag, apt apt-private private-list.cc and
// private-output.cc ListSingleVersion, dnf 4 dnf/cli/output.py fmtColumns
// and cli.py check_updates, dnf5 libdnf5-cli package_list_sections.cpp
// print_json, flatpak app/flatpak-table-printer.c. paru-qua-failed.err is
// paru 2.2.0's stderr from `LC_ALL=C paru -Qua --devel --aururl
// https://aur.invalid` on home on 2026-11-12, exit 1 with no stdout.
const fixture = name => ({ fixture: name });
const fixtureText = input => typeof input === "string" ? input : fs.readFileSync(path.join(FIXTURES, input.fixture), "utf8");
const PARSE_ROWS = [
    ["checkupdates", "arrow", fixture("checkupdates.txt"), [["bpf", "7.2.7-1", "7.2.8-1"], ["coreutils", "9.11-2.1", "9.12-2.1"],
        ["python-cattrs", "26.2.0-1", "26.2.1-1"], ["python-dbus", "1.4.0-2", "1.5.0-1"], ["shellcheck", "0.11.0-140", "0.11.0-142"],
        ["sunshine", "2026.922.203725-1", "2026.928.163558-1"]]],
    ["paru's devel update", "arrow", fixture("paru.txt"), [["kendex-git", "1:r1621.bf9bed514-1", "latest-commit"]]],
    ["yay's age tags", "arrow", fixture("yay.txt"), [["yay", "12.4.2-1", "12.5.0-1"], ["go-task-bin", "3.40.0-1", "3.41.0-1"], ["zen-browser-bin", "1.7b-1", "1.8b-1"]]],
    ["arrow: no output", "arrow", "", []],
    ["arrow: an ignored package is not counted", "arrow", "linux 6.9-1 -> 6.10-1 [ignored]\nbash 5.2-1 -> 5.3-1\n", [["bash", "5.2-1", "5.3-1"]]],
    ["arrow: an unknown tag", "arrow", "bash 5.2-1 -> 5.3-1 [soon]\n", "unparseable line=1"],
    ["arrow: an error line", "arrow", "bash 5.2-1 -> 5.3-1\nerror: failed to synchronize all databases\n", "unparseable line=2"],
    ["arrow: a coloured line", "arrow", "\u001b[1mbash\u001b[0m 5.2-1 -> 5.3-1\n", "unparseable line=1"],
    ["arrow: no arrow", "arrow", "bash 5.2-1 5.3-1\n", "unparseable line=1"],
    ["apt", "apt", fixture("apt.txt"), [["bash", "5.3-4", "5.3-5"], ["libssl3t64", "3.6.2-1", "3.6.2-2"]]],
    ["apt: the progress line alone", "apt", "Listing... Done\n", []],
    ["apt: its CLI warning on stdout", "apt", "Listing...\nWARNING: apt does not have a stable CLI interface. Use with caution in scripts.\n", "unparseable line=2"],
    ["apt: an installed package", "apt", "Listing...\nbash/now 5.2 amd64 [installed,local]\n", "unparseable line=2"],
    ["dnf 4, a long name wrapped and the obsoletes left out", "dnf", fixture("dnf.txt"), [["bash", null, "5.2.26-3.fc40"],
        ["python3-sphinxcontrib-applehelp-doc-extra", null, "2.0.0-1.fc40"], ["dnf-plugins-core", null, "4.9.0-1.fc40"]]],
    ["dnf 4: no output", "dnf", "", []],
    ["dnf 4: the blank line alone", "dnf", "\n", []],
    ["dnf 4: the metadata notice -q removes", "dnf", "Last metadata expiration check: 0:01:02 ago on Mon 28 Sep 2026.\n\nbash.x86_64 5.2-1.fc40 updates\n", "unparseable line=1"],
    ["dnf 4: a row cut short", "dnf", "\nbash.x86_64 5.2-1.fc40\n", "unparseable line=2"],
    ["dnf5 JSON, the obsoletes left out", "dnf5", fixture("dnf5.json"), [["bash", null, "5.3.0-2.fc44"], ["dnf5", null, "5.4.6.0-1.fc44"]]],
    ["dnf5: no section", "dnf5", "{}\n", []],
    ["dnf5: text before the JSON", "dnf5", "Updating and loading repositories:\n{}\n", "unparseable json"],
    ["dnf5: an unknown section", "dnf5", "{\"upgradeable_packages\":[]}\n", "unparseable key=upgradeable_packages"],
    ["dnf5: an entry without a version", "dnf5", "{\"upgrades\":[{\"name\":\"bash\",\"arch\":\"x86_64\"}]}\n", "unparseable entry=0"],
    ["flatpak", "flatpak", fixture("flatpak.txt"), [["org.gnome.Loupe", null, "stable"], ["org.gnome.Platform", null, "47"], ["org.freedesktop.Platform.GL.default", null, "24.08"]]],
    ["flatpak: no output", "flatpak", "", []],
    ["flatpak: a title row", "flatpak", "Application ID\tBranch\n", "unparseable line=1"],
    ["flatpak: a third column", "flatpak", "org.gnome.Loupe\tstable\tflathub\n", "unparseable line=1"],
    ["mise", "mise", fixture("mise.json"), [["aqua:google-antigravity/antigravity-cli", "1.2.11", "1.2.12"], ["claude", "2.1.283", "2.1.284"], ["npm:vercel", "60.1.1", "60.1.3"]]],
    ["mise: nothing outdated", "mise", "{}\n", []],
    ["mise: a tool not yet installed", "mise", "{\"node\":{\"current\":null,\"latest\":\"22.1.0\"}}\n", [["node", null, "22.1.0"]]],
    ["mise: a tool without a latest version", "mise", "{\"node\":{\"current\":\"22.0.0\"}}\n", "unparseable tool=node"],
    ["mise: an array", "mise", "[]\n", "unparseable json"]
];

// Query rows: name, manager, binary, and the query or why it is skipped.
const q = (argv, exits, parser, timeout) => ({ check: { argv, exits, parser, timeout } });
const ROWS = { "0": "rows" };
const CHECK_ROWS = [
    ["pacman runs checkupdates", "pacman", "pacman", q(["checkupdates"], { "0": "updates", "2": "none" }, "arrow", 120)],
    ["aur runs its helper", "aur", "yay", { ...q(["yay", "-Qua"], { "0": "updates", "1": "none" }, "arrow", 120), origin: "aur" }],
    ["apt lists the upgradable packages", "apt", "apt-get", q(["apt", "list", "--upgradable"], ROWS, "apt", 120)],
    ["dnf5 answers in JSON", "dnf", "dnf5", q(["dnf5", "check-upgrade", "--json"], ROWS, "dnf5", 120)],
    ["dnf 4 answers in columns", "dnf", "dnf", q(["dnf", "-q", "check-update"], { "0": "none", "100": "updates" }, "dnf", 120)],
    ["nix has no query", "nix", "nix", { skipped: "no-check" }],
    ["flatpak lists its updates", "flatpak", "flatpak", q(["flatpak", "remote-ls", "--updates", "--columns=application,branch"], ROWS, "flatpak", 120)],
    ["a verified file's check is vgshell-pkg's", "verified-file", "pacman", q(["{pkg}", "file-check", "verified-file"], { "0": "updates", "1": "none", "2": "unused" }, "arrow", 120)],
    ["a release deb's check is vgshell-pkg's", "deb-file", "apt-get", q(["{pkg}", "file-check", "deb-file"], { "0": "updates", "1": "none", "2": "unused" }, "arrow", 120)],
    ["a release rpm's check is vgshell-pkg's", "rpm-file", "dnf5", q(["{pkg}", "file-check", "rpm-file"], { "0": "updates", "1": "none", "2": "unused" }, "arrow", 120)],
    ["mise waives the release-age cooldown", "mise", "mise", q(["env", "MISE_MINIMUM_RELEASE_AGE=0", "mise", "outdated", "--json"], ROWS, "mise", 120)]
];

// Outcome rows: name, manager, binary, exit status, stdout, and the
// packages as [name, old, new] or the check's error, then stderr (a string,
// or { fixture } as in the parser rows).
// paru v2.2.1 src/devel.rs ls_remote, src/lib.rs print_error,
// src/upgrade.rs skipped devel checks and src/query.rs print_upgrade.
const develTimeout = "error: timed out looking for devel update: https://example.org/tool.git\n";
const OUTCOME_ROWS = [
    ["checkupdates 2 is none", "pacman", "pacman", 2, "", []],
    ["checkupdates 1 is a failure", "pacman", "pacman", 1, "", "exit=1"],
    ["checkupdates 0 reads the rows", "pacman", "pacman", 0, "bpf 7.2.7-1 -> 7.2.8-1\n", [["bpf", "7.2.7-1", "7.2.8-1"]]],
    ["yay 1 is none", "aur", "yay", 1, "", []],
    ["paru 1 without diagnostics is none", "aur", "paru", 1, "", [], ""],
    ["paru 1 with a failed request is an error", "aur", "paru", 1, "", "exit=1 stderr=error: error sending request for url (https://aur.invalid/rpc): error trying to connect: dns error: failed to lookup address information: Name or service not known: error trying to connect: dns error: failed to lookup address information: Name or service not known: dns error: failed to lookup address information: Name or service not known: failed to lookup address information: Name or service not known", fixture("paru-qua-failed.err")],
    ["yay 1 with a failed request is an error", "aur", "yay", 1, "", "exit=1 stderr=Get https://aur.archlinux.org/rpc: network is unreachable", "Get https://aur.archlinux.org/rpc: network is unreachable\n"],
    ["an unlisted failure retains its diagnostic", "aur", "paru", 2, "", "exit=2 stderr=error: failed to initialize alpm library", "error: failed to initialize alpm library\n"],
    ["paru keeps updates alongside timed-out lookups", "aur", "paru", 0, "tool 1 -> 2\n", [["tool", "1", "2"]], develTimeout + develTimeout, 2],
    ["paru exits 1 with an unchecked source", "aur", "paru", 1, "", [], develTimeout, 1],
    ["paru keeps another failure on exit 1", "aur", "paru", 1, "", "exit=1 stderr=error: failed to initialize alpm library", develTimeout + "error: failed to initialize alpm library\n"],
    ["paru ignores a warning and an ignored upgrade", "aur", "paru", 0, "tool 1 -> 2\nother 1 -> 2 [ignored]\n", [["tool", "1", "2"]], "warning: other: skipping devel update check (ignored)\n"],
    ["a warning quoting a timeout is not an error", "aur", "paru", 0, "tool 1 -> 2\n", [["tool", "1", "2"]], "warning: " + develTimeout],
    ["yay does not use paru's diagnostics", "aur", "yay", 0, "tool 1 -> 2\n", [["tool", "1", "2"]], develTimeout],
    ["dnf 100 reads the rows", "dnf", "dnf", 100, "\nbash.x86_64 5.2-1.fc40 updates\n", [["bash", null, "5.2-1.fc40"]]],
    ["dnf 0 is none", "dnf", "dnf", 0, "", []],
    ["dnf 1 is a failure", "dnf", "dnf", 1, "", "exit=1"],
    ["dnf5's JSON query never exits 100", "dnf", "dnf5", 100, "{}\n", "exit=100"],
    ["dnf5 before 5.4.0 refuses --json with 2", "dnf", "dnf5", 2, "", "exit=2"],
    ["an unreadable line fails the check", "flatpak", "flatpak", 0, "Application ID\tBranch\n", "unparseable line=1"],
    ["flatpak 1 is a failure", "flatpak", "flatpak", 1, "", "exit=1"]
];

// Query rows: name, manager, query, the value, the commands on PATH, and
// the argv, or the refusal's first line.
const QUERY_ROWS = [
    ["pacman owner", "pacman", "owner", "/usr/share/vgshell/VERSION", ["pacman"], ["pacman", "-Qoq", "/usr/share/vgshell/VERSION"]],
    ["pacman installed", "pacman", "installed", "vgshell-git", ["pacman"], ["pacman", "-Q", "--", "vgshell-git"]],
    ["apt owner through dpkg", "apt", "owner", "/usr/share/vgshell/VERSION", ["apt-get"], ["dpkg", "-S", "/usr/share/vgshell/VERSION"]],
    ["apt installed through dpkg-query", "apt", "installed", "vgshell", ["apt-get"], ["dpkg-query", "-W", "--showformat=${Version}\n", "--", "vgshell"]],
    ["dnf owner through rpm names the package alone", "dnf", "owner", "/usr/share/vgshell/VERSION", ["dnf5"], ["rpm", "-qf", "--queryformat", "%{NAME}\n", "/usr/share/vgshell/VERSION"]],
    ["dnf installed through rpm by provide", "dnf", "installed", "nodejs", ["dnf5"], ["rpm", "-q", "--whatprovides", "--queryformat", "%{VERSION}\n", "--", "nodejs"]],
    ["aur owner through pacman", "aur", "owner", "/usr/share/vgshell/VERSION", ["paru"], ["pacman", "-Qoq", "/usr/share/vgshell/VERSION"]],
    ["mise owner lists every installed tool", "mise", "owner", "/home/method/.local/bin/tool", ["mise"], ["mise", "ls", "--installed", "--json"]],
    ["pacman removable is a dry run of the removal", "pacman", "removable", "vgshell-git", ["pacman"], ["pacman", "-Rs", "--print", "--", "vgshell-git"]],
    ["apt asks no removable query", "apt", "removable", "vgshell", ["apt-get"], "manager=apt query=removable reason=unsupported"],
    ["a removable name keeps the name grammar", "pacman", "removable", "-Rdd", ["pacman"], "name=\"-Rdd\" reason=grammar"],
    ["aur asks no installed query", "aur", "installed", "vgshell", ["paru"], "manager=aur query=installed reason=unsupported"],
    ["aur still needs no helper binary for its owner query", "aur", "owner", "/usr/share/vgshell/VERSION", [], ["pacman", "-Qoq", "/usr/share/vgshell/VERSION"]],
    ["an owner path must be absolute", "pacman", "owner", "VERSION", ["pacman"], "path=\"VERSION\" reason=relative"],
    ["an installed name keeps the name grammar", "pacman", "installed", "-Qi", ["pacman"], "name=\"-Qi\" reason=grammar"],
    ["a query whose binary is absent", "pacman", "owner", "/usr/share/vgshell/VERSION", [], "manager=pacman reason=absent binaries=pacman"]
];

// Answer rows: name, manager, query, what the query printed, the answer.
const ANSWER_ROWS = [
    ["pacman -Qoq prints the name", "pacman", "owner", "vgshell-git\n", "vgshell-git"],
    ["pacman -Q drops the epoch and the pkgrel", "pacman", "installed", "vgshell-git 1:0.1.0.r40.gabc1234-2\n", "0.1.0.r40.gabc1234"],
    ["pacman -Q without an epoch", "pacman", "installed", "vgshell 0.1.0-1\n", "0.1.0"],
    ["dpkg -S names the package before its colon", "apt", "owner", "vgshell: /usr/share/vgshell/VERSION\n", "vgshell"],
    ["dpkg -S with an architecture qualifier", "apt", "owner", "vgshell:amd64: /usr/share/vgshell/VERSION\n", "vgshell"],
    ["a Debian version drops the epoch and the revision", "apt", "installed", "1:0.1.0-3\n", "0.1.0"],
    ["a Debian upstream version may hold a dash", "apt", "installed", "1.2-3-1\n", "1.2-3"],
    ["a native Debian version has no revision", "apt", "installed", "0.1.0\n", "0.1.0"],
    ["rpm prints the name", "dnf", "owner", "vgshell\n", "vgshell"],
    ["rpm prints the version", "dnf", "installed", "0.1.0^40.gitabc1234\n", "0.1.0^40.gitabc1234"],
    ["a message is no answer", "pacman", "owner", "error: No package owns /x\n", null],
    ["the first line alone is read", "pacman", "installed", "\nvgs 0.1.0-1\n", null]
];

// Owner answer rows for a roots owner: name, manager, stdout, command path,
// real path, binary path, the realpath map, and answer.
const OWNER_ANSWER_ROWS = [
    ["mise install root holds the real command path", "mise", JSON.stringify({ "npm:agent-browser": [{ install_path: "/mise/installs/npm-agent-browser/0.38.2" }] }), "/mise/installs/npm-agent-browser/latest/bin/agent-browser", "/mise/installs/npm-agent-browser/0.38.2/bin/agent-browser", "/usr/bin/mise", {}, "npm:agent-browser"],
    ["mise realpaths a symlinked latest directory", "mise", JSON.stringify({ "npm:agent-browser": [{ install_path: "/mise/installs/npm-agent-browser/latest" }] }), "/mise/installs/npm-agent-browser/latest/bin/agent-browser", "/mise/installs/npm-agent-browser/0.38.2/bin/agent-browser", "/usr/bin/mise", { "/mise/installs/npm-agent-browser/latest": "/mise/installs/npm-agent-browser/0.38.2" }, "npm:agent-browser"],
    ["mise roots do not hold an outside command", "mise", JSON.stringify({ "npm:agent-browser": [{ install_path: "/mise/installs/npm-agent-browser/0.38.2" }] }), "/home/method/.local/bin/agent-browser", "/home/method/.local/bin/agent-browser", "/usr/bin/mise", {}, null],
    ["mise malformed JSON owns nothing", "mise", "[]", "/mise/installs/npm-agent-browser/0.38.2/bin/agent-browser", "/mise/installs/npm-agent-browser/0.38.2/bin/agent-browser", "/usr/bin/mise", {}, null],
    ["a Unix mise shim is owned by the matching tool", "mise", JSON.stringify({ "npm:agent-browser": [{ install_path: "/mise/installs/npm-agent-browser/0.38.2" }] }), "/home/method/.local/share/mise/shims/agent-browser", "/usr/bin/mise", "/usr/bin/mise", {}, "npm:agent-browser"]
];

const realpathOf = map => file => Object.prototype.hasOwnProperty.call(map, file) ? map[file] : file;

const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const triples = packages => packages.map(p => [p.name, p.old, p.new]);

function verifyTable(t) {
    const failures = tableErrors(t);
    const read = (query, stdout, status = 0, stderr = "") => t.installedPartsAnswer(query, { status, stdout, stderr });
    for (const [name, got, want] of [
        ["provider argv", t.installedPartsQueries(["glibc", "vsys"]), [["pacman", "-Qq", "--", "glibc", "vsys"], ["pacman", "-Qmq"]]],
        ["option refused", t.installedPartsQueries(["--help"]), null],
        ["installed providers", read("providers", fixtureText(fixture("pacman-providers.txt"))), ["glibc", "vsys-git"]],
        ["foreign packages", read("foreign", fixtureText(fixture("pacman-foreign.txt"))), ["vsys-git", "unrelated"]],
        ["no foreign packages", read("foreign", "", 1), []],
        ["missing provider", read("providers", "", 1), null],
        ["unexpected foreign output", read("foreign", "unrelated\n", 1), null],
        ["option in result", read("providers", "--help\n"), null],
        ["foreign diagnostic", read("foreign", "", 1, "error"), null]
    ]) if (!same(got, want)) failures.push(name + ": got " + JSON.stringify(got));
    const onPathOf = list => command => list.includes(command);
    const daily = { ok: true, argv: ["/usr/bin/sudo", "-n", "-k", "-u", "root", "--", "/usr/bin/pacman", "-Syu", "--noconfirm"] };
    for (const commands of [["pacman"], ["pacman", "paru", "yay", "doas"]]) {
        if (!same(t.autoSystem(t.detect("ID=arch", onPathOf(commands))), daily))
            failures.push("Auto update must use the exact grant argv");
    }
    if (t.autoSystem(t.detect("ID=arch", onPathOf(["paru", "yay"]))).ok || typeof t.autoAur !== "undefined")
        failures.push("Auto update must refuse AUR-only plans");
    for (const [text, binary] of [["ID=fedora\nVERSION_ID=44", "dnf5"], ["ID=debian\nVERSION_CODENAME=forky", "apt-get"], ["ID=nixos", "nix"]]) {
        for (const commands of [[binary], [binary, "pacman"]]) {
            if (t.autoSystem(t.detect(text, onPathOf(commands))).ok)
                failures.push("Auto update must not grant access on " + text);
        }
    }
    // The preparation installs nothing, and the press asks through sudo alone.
    const install = ["paru", "-S", "--redownload=yes", "--skipreview", "--noconfirm", "--nouseask", "--nosudoloop"];
    for (const [words, want] of [
        [["order", ["a", "b"]], ["paru", "-Po", "--", "a", "b"]],
        [["recipe", ["a", "b"]], ["paru", "-G", "--", "aur/a", "aur/b"]],
        [["info", ["/a.pkg.tar.zst"]], ["bsdtar", "-xOqf", "/a.pkg.tar.zst", ".PKGINFO"]],
        [["missing", ["a", "b>=2"]], ["pacman", "-T", "--", "a", "b>=2"]],
        [["build"], ["setpriv", "--no-new-privs", "--", "makepkg", "-C", "--noconfirm"]],
        [["install", ["a", "b"], "/guard", false], [...install, "--makepkg", "/guard", "--", "aur/a", "aur/b"]],
        [["install", ["a"], "/guard", true], [...install, "--nodevel", "--makepkg", "/guard", "--", "aur/a"]]
    ]) if (!same(t.prepareStep(...words), want)) failures.push("prepare step: " + JSON.stringify(t.prepareStep(...words)));
    for (const [name, text, commands, want] of DETECT_ROWS) {
        const got = t.detect(text, onPathOf(commands));
        if (!same(got, want)) failures.push("detect: " + name + ": got " + JSON.stringify(got));
    }
    for (const [name, text, want] of ID_ROWS) {
        const got = t.osReleaseIds(text);
        if (!same(got, want)) failures.push("os-release: " + name + ": got " + JSON.stringify(got));
    }
    const covered = new Set();
    for (const [name, manager, action, names, commands, want] of PLAN_ROWS) {
        const got = t.plan(manager, action, names, onPathOf(commands));
        const expected = typeof want === "string" ? { ok: false, error: want } : { ok: true, plan: { manager, binary: want.binary, action, elevate: want.elevate, steps: want.steps } };
        if (!same(got, expected)) failures.push("plan: " + name + ": got " + JSON.stringify(got));
        covered.add(manager + " " + action);
    }
    for (const row of t.MANAGERS) for (const action of t.ACTIONS)
        if (!covered.has(row.id + " " + action)) failures.push("plan: no row for " + row.id + " " + action);
    for (const binary of ["paru", "yay"]) for (const action of ["upgrade", "reinstall", "remove"])
        for (const skipReview of [false, true]) for (const config of [undefined, "/run/update/pacman.conf"]) {
            const names = action === "upgrade" ? [] : ["vgshell-git"];
            const plan = t.plan("aur", action, names, onPathOf([binary]), undefined, config).plan;
            const configured = config === undefined ? [] : ["--config", config];
            const reviewCommand = action === "remove" ? undefined : "/run/update/review-run/review";
            const buildCommand = action === "remove" ? undefined : "/run/update/review-run/build";
            const words = binary === "paru" && action !== "remove" ? [...(skipReview ? ["--skipreview"] : ["--review", "--nosudoloop", "--fm", reviewCommand, "--makepkg", buildCommand, "--nofailfast"]), "--batchinstall"] : [];
            const expected = [binary, ...configured, ...words, { upgrade: "-Sua", reinstall: "-S", remove: "-Rns" }[action], ...(names.length ? ["--", ...names] : [])];
            const steps = [expected, ...(words.length ? [[binary, ...configured, "--gendb"]] : [])];
            if (!same(t.reviewedBuild(plan, reviewCommand, skipReview, config, buildCommand).steps, steps))
                failures.push("reviewed build: " + JSON.stringify({binary, action, skipReview, config}));
            // A reviewed paru step never builds without the build guard.
            if (binary === "paru" && action !== "remove" && !skipReview) for (const [missing, review, build] of [["review", undefined, buildCommand], ["build guard", reviewCommand, undefined]]) {
                let threw = false;
                try { t.reviewedBuild(t.plan("aur", action, names, onPathOf([binary]), undefined, config).plan, review, false, config, build); } catch (_) { threw = true; }
                if (!threw) failures.push("reviewed build without its " + missing + " command: " + JSON.stringify({action, config}));
            }
        }
    for (const [name, manager, missing, outdated, commands, want] of OWED_ROWS) {
        const got = t.planOwed(manager, missing, outdated, onPathOf(commands));
        const steps = got.ok ? got.plan.steps : got.error;
        if (!same(steps, want)) failures.push("owed: " + name + ": got " + JSON.stringify(got));
    }
    const ignoring = new Set();
    for (const [name, manager, ignored, commands, want] of IGNORE_ROWS) {
        const got = t.plan(manager, "upgrade", [], onPathOf(commands), ignored);
        const binary = commands[0];
        const expected = typeof want === "string" ? { ok: false, error: want } : { ok: true, plan: { manager, binary, action: "upgrade", elevate: manager === "pacman", steps: want } };
        if (!same(got, expected)) failures.push("ignore: " + name + ": got " + JSON.stringify(got));
        if (typeof want !== "string" && ignored.length > 0) ignoring.add(manager);
    }
    for (const required of ["pacman", "aur"]) if (!ignoring.has(required)) failures.push("ignore: no row keeps a package out of a " + required + " upgrade");
    for (const row of t.MANAGERS) {
        if (row.upgrade === null || ignoring.has(row.id)) continue;
        const got = t.plan(row.id, "upgrade", [], () => true, ["foo"]);
        if (!same(got, { ok: false, error: "manager=" + row.id + " option=ignore reason=unsupported" })) failures.push("ignore: " + row.id + " keeps a package out: got " + JSON.stringify(got));
    }
    const queried = new Set();
    for (const [name, manager, query, value, commands, want] of QUERY_ROWS) {
        const got = t.queryArgv(manager, query, value, onPathOf(commands));
        const expected = typeof want === "string" ? { ok: false, error: want } : { ok: true, argv: want };
        if (!same(got, expected)) failures.push("query: " + name + ": got " + JSON.stringify(got));
        queried.add(manager + " " + query);
    }
    for (const row of t.MANAGERS) for (const query of t.QUERIES)
        if (row[query] !== null && !queried.has(row.id + " " + query)) failures.push("query: no row for " + row.id + " " + query);
    for (const [name, manager, query, stdout, want] of ANSWER_ROWS) {
        const got = t.queryAnswer(manager, query, stdout);
        if (got !== want) failures.push("answer: " + name + ": got " + JSON.stringify(got));
    }
    for (const [name, manager, stdout, commandPath, realPath, binaryPath, map, want] of OWNER_ANSWER_ROWS) {
        const got = t.ownerAnswer(manager, stdout, commandPath, realPath, binaryPath, realpathOf(map));
        if (got !== want) failures.push("ownerAnswer: " + name + ": got " + JSON.stringify(got));
    }
    // mise v2026.12.21 src/cli/ls.rs:264–316,620–643,799–831.
    const list = fixtureText(fixture("mise-herdr.json"));
    const key = "http:herdr-core";
    for (const [input, want] of [
        [list, { version: "0.1.23", install_path: "/mise/installs/http-herdr-core/0.1.23" }],
        ["{}", null], ["[]", false], ["bad", false],
        [list.replace('"active": false', '"active": true'), false],
        [list.replace('"active": true', '"active": false'), false],
        [list.replace('"installed": true, "active": true', '"installed": false, "active": true'), false],
        [list.replace('"/mise/installs/http-herdr-core/0.1.23"', '"relative"'), false]
    ]) {
        if (!same(t.miseActive(input, key), want)) failures.push("mise active install: " + input);
    }
    for (const [name, manager, action, commands, want] of PICKER_ROWS) {
        const got = t.pickerFor(manager, action, onPathOf(commands));
        const expected = typeof want === "string" ? { ok: false, error: want } : Object.assign({ ok: true }, want);
        if (!same(got, expected)) failures.push("picker: " + name + ": got " + JSON.stringify(got));
    }
    if (!same(t.ELEVATORS, ["sudo", "doas", "run0"])) failures.push("elevators: got " + JSON.stringify(t.ELEVATORS));
    // Each elevator's credential drop, which pkg-review.js runs before an agent.
    if (!same(Object.keys(t.CREDENTIAL_DROPS), t.ELEVATORS)) failures.push("credential drops: keys " + JSON.stringify(Object.keys(t.CREDENTIAL_DROPS)));
    for (const [elevator, want] of [["sudo", { argv: ["sudo", "-k"], unended: null }], ["doas", null],
        ["run0", { argv: ["pkcheck", "--revoke-temp"], unended: { stderr: "Error getting session: ",
            check: ["pkcheck", "--action-id", "org.freedesktop.systemd1.manage-units", "--process", "{process}"], unheld: [1, 2] } }]])
        if (!same(t.CREDENTIAL_DROPS[elevator], want)) failures.push("credential drop: " + elevator + ": got " + JSON.stringify(t.CREDENTIAL_DROPS[elevator]));
    for (const [name, configured, commands, want] of ELEVATOR_ROWS) {
        const got = t.elevator(configured, onPathOf(commands));
        const expected = want.includes("=") ? { ok: false, error: want } : { ok: true, command: want };
        if (!same(got, expected)) failures.push("elevator: " + name + ": got " + JSON.stringify(got));
    }
    for (const [name, packages, found, want, holder] of PACKAGE_FOR_ROWS) {
        const got = t.packageFor(packages, found, holder);
        if (!same(got, want)) failures.push("packageFor: " + name + ": got " + JSON.stringify(got));
    }
    for (const [name, rows, found, picks, groups, names] of INSTALL_GROUP_ROWS) {
        const plan = t.installGroups(rows.map((packages, index) => ({ packages, name: names === undefined ? undefined : names[index] })), found);
        const gotPicks = plan.picks.map(p => p === null ? null : p.manager + "/" + p.name);
        const gotGroups = plan.groups.map(g => [g.manager, g.primary, g.names, g.installs, g.installs ? t.installArgs(g) : null]);
        if (!same(gotPicks, picks)) failures.push("installGroups: " + name + ": picks " + JSON.stringify(gotPicks));
        if (!same(gotGroups, groups)) failures.push("installGroups: " + name + ": groups " + JSON.stringify(gotGroups));
    }
    const refusal = (() => { try { t.installArgs({ manager: "nix", primary: true, names: ["gum"], installs: false }); return "answered"; } catch (e) { return e.message; } })();
    if (refusal !== "installArgs: manager nix has no install steps") failures.push("installArgs: a manager without install steps: got " + JSON.stringify(refusal));

    const parsed = new Set();
    for (const [name, parser, input, want] of PARSE_ROWS) {
        const r = t.PARSERS[parser](fixtureText(input));
        const got = r.ok ? triples(r.packages) : r.error;
        if (!same(got, want)) failures.push("parse: " + name + ": got " + JSON.stringify(got));
        parsed.add(parser);
    }
    const parsers = Object.keys(t.PARSERS);
    if (parsers.length < 6) failures.push("parse: fewer than six parsers; the loader read no PARSERS");
    for (const parser of parsers) if (!parsed.has(parser)) failures.push("parse: no row for parser " + parser);

    const checked = new Set();
    for (const [name, manager, binary, want] of CHECK_ROWS) {
        const got = t.checkFor(manager, binary);
        if (!same(got, want)) failures.push("check: " + name + ": got " + JSON.stringify(got));
        checked.add(manager);
    }
    for (const row of t.MANAGERS) if (!checked.has(row.id)) failures.push("check: no row for " + row.id);

    // pacman 7.1.0 asks to import the key of a `.sig` beside a -U file
    // into the system keyring (lib/libalpm/be_package.c:729-771).
    const files = t.filePlan("verified-file", "install", [{ name: "g", fetched: "/u/g.pkg.tar.zst", fetchedSig: "/u/g.pkg.tar.zst.sig", filename: "g.pkg.tar.zst", key: "/k.gpg" }], () => true);
    const target = files.ok ? files.plan.steps.find(step => step.includes("-U")).slice(-1)[0] : null;
    if (target === null || files.plan.steps.some(step => step.some(arg => arg.endsWith(".sig") && path.dirname(arg) === path.dirname(target))))
        failures.push("filePlan: a signature sits beside the -U file: " + JSON.stringify(files));

    failures.push(...verifyOutcomes(t));
    return failures;
}

// The verified-file source as the user meets it, from the database
// (built here) and files under scripts/fixtures/pkg/verified-file/, with
// stub curl, pacman and pacman-conf and the real bsdtar, vercmp, gpgv and
// shipped key. The fixture package is signed by a throwaway key, not the
// pinned one.
const PINNED = "40DFB630FF42BCFFB047046CF0134EE680CAC571";
function verifyFileSource(tmp) {
    const failures = [], { repo } = require("./vgshell-pkg-shared.js");
    const fix = path.join(tmp, "fix"), stubs = path.join(tmp, "stubs"), runtime = path.join(tmp, "runtime");
    for (const dir of [fix, stubs, runtime]) fs.mkdirSync(dir, { mode: 0o700 });
    const stub = (name, body) => fs.writeFileSync(path.join(stubs, name), "#!/bin/sh\n" + body + "\n", { mode: 0o755 });
    stub("curl", "[ -z \"$SLOW\" ] || { : >\"$SLOW\"; exec sleep 30; }\nfor a; do [ \"$p\" = --output ] && o=$a; p=$a; done; cp -- \"$FIX/${p##*/}\" \"$o\" || exit 22");
    stub("pacman", "[ \"$1\" = -Q ] || exit 99; [ -n \"$INSTALLED\" ] || exit 1; echo \"gliff $INSTALLED\"");
    stub("pacman-conf", "case $1 in Architecture) echo x86_64 ;; LocalFileSigLevel) [ -n \"$LOCAL_UNSET\" ] || printf 'PackageOptional\\nPackageTrustedOnly\\n' ;; SigLevel) printf 'PackageRequired\\nPackageTrustedOnly\\n' ;; *) exit 1 ;; esac");
    const pkg = "gliff-9.9-1-x86_64.pkg.tar.zst";
    for (const file of [pkg, pkg + ".sig"]) fs.copyFileSync(path.join(FIXTURES, "verified-file", file), path.join(fix, file));
    const sha = require("node:crypto").createHash("sha256").update(fs.readFileSync(path.join(fix, pkg))).digest("hex");
    // WORLD: the installed gliff, the database's one entry (LISTED, gliff
    // unless named) and the stubs' switches in EXTRA.
    const world = (installed, version, filename, extra = {}, listed = "gliff") => {
        const entry = path.join(tmp, "desc", "gliff-" + version);
        fs.mkdirSync(entry, { recursive: true });
        fs.writeFileSync(path.join(entry, "desc"), `%FILENAME%\n${filename}\n\n%NAME%\n${listed}\n\n%VERSION%\n${version}\n\n%SHA256SUM%\n${sha}\n\n`);
        require("node:child_process").execFileSync("bsdtar", ["-cf", path.join(fix, "omarchy.db"), "-C", path.join(tmp, "desc"), "gliff-" + version]);
        fs.rmSync(path.join(tmp, "desc"), { recursive: true });
        Object.assign(process.env, { PATH: stubs + path.delimiter + PATH, FIX: fix, INSTALLED: installed, XDG_RUNTIME_DIR: runtime, LOCAL_UNSET: "", SLOW: "" }, extra);
    };
    const PATH = process.env.PATH;
    const fetchKey = () => { try { require("../bin/lib/pkg-file.js").fetch("verified-file", "gliff", fs.mkdtempSync(path.join(tmp, "f-"))); return "fetched"; } catch (e) { return e.first.split(" ")[0]; } };
    world("", "9.9-1", pkg);
    if (fetchKey() !== "signature=invalid") failures.push("a file the pinned key did not sign is fetched: " + fetchKey());
    world("0.4.1-1", "0.4.0-1", "gliff-0.4.0-1-x86_64.pkg.tar.zst");
    if (fetchKey() !== "version=older") failures.push("an older version is fetched: " + fetchKey());
    // pacman.conf without LocalFileSigLevel: libalpm takes SigLevel's Required.
    world("", "9.9-1", pkg, { LOCAL_UNSET: "1" });
    if (fetchKey() !== "local-file-siglevel=required") failures.push("an inherited required signature level is not refused: " + fetchKey());
    world("0.4.1-1", "0.4.2-1", "gliff-0.4.2-1-x86_64.pkg.tar.zst");
    const check = () => JSON.parse(require("node:child_process").execFileSync(path.join(repo, "bin", "vgshell-pkg"), ["check", "--json", "--source", "verified-file"], { encoding: "utf8" }));
    const shown = check();
    if (!same(shown.map(r => [r.source, r.error, triples(r.packages)]), [["verified-file", null, [["gliff", "0.4.1-1", "0.4.2-1"]]]])) failures.push("a newer version is not an update: " + JSON.stringify(shown));
    world("", "0.4.2-1", "gliff-0.4.2-1-x86_64.pkg.tar.zst");
    if (!same(check(), [])) failures.push("a source with nothing installed lists a row");
    world("0.4.1-1", "0.4.2-1", "other-0.4.2-1-x86_64.pkg.tar.zst", {}, "other");
    const dropped = check();
    if (dropped.length !== 1 || dropped[0].count !== null || !String(dropped[0].error).includes("database=unlisted")) failures.push("an installed package the database dropped reads as current: " + JSON.stringify(dropped));
    // A TERM to the check's process group during its download, as runCheck's
    // timeout sends, leaves no private folder; the curl stub's marker is the
    // barrier, and bash's job control gives the check its own group.
    world("0.4.1-1", "0.4.2-1", "gliff-0.4.2-1-x86_64.pkg.tar.zst", { SLOW: path.join(tmp, "curl-started") });
    const stopped = require("node:child_process").execFileSync("bash", ["-c", "set -m; \"$1\" file-check verified-file >/dev/null 2>&1 & pid=$!; for i in $(seq 200); do [ -e \"$SLOW\" ] && break; sleep 0.05; done; kill -TERM -- -\"$pid\"; s=0; wait \"$pid\" || s=$?; echo $s", "bash", path.join(repo, "bin", "vgshell-pkg")], { encoding: "utf8", timeout: 30000 }).trim();
    const left = fs.readdirSync(path.join(runtime, "vgshell")).filter(name => name.startsWith("pkgfile-"));
    if (stopped !== "143" || left.length > 0 || !fs.existsSync(process.env.SLOW)) failures.push("a stopped check: exit " + stopped + ", folders left " + JSON.stringify(left));
    process.env.PATH = PATH;
    // The prune step, run over two scratch folders standing in for the
    // cache: the older gliff and its signature go; the new one, its
    // signature and another package whose name extends gliff's stay.
    const t = load(TABLE), files = t.managerRow("verified-file").files, cache = { [files.dir]: path.join(tmp, "pkgfile"), [files.sigDir]: path.join(tmp, "pkgsig") };
    const plan = t.filePlan("verified-file", "update", [{ name: "gliff", fetched: "/u/f", fetchedSig: "/u/f.sig", filename: "gliff-0.5-1-x86_64.pkg.tar.zst", key: "/k" }], () => true).plan;
    const keep = ["pkgfile/gliff-0.5-1-x86_64.pkg.tar.zst", "pkgfile/gliff-git-1-1-x86_64.pkg.tar.zst", "pkgsig/gliff-0.5-1-x86_64.pkg.tar.zst.sig"];
    for (const file of [...keep, "pkgfile/gliff-0.4-1-x86_64.pkg.tar.zst", "pkgsig/gliff-0.4-1-x86_64.pkg.tar.zst.sig"]) {
        fs.mkdirSync(path.join(tmp, path.dirname(file)), { recursive: true });
        fs.writeFileSync(path.join(tmp, file), "");
    }
    const prune = plan.steps[plan.steps.length - 1].map(arg => cache[arg] || arg);
    require("node:child_process").execFileSync(prune[0], prune.slice(1));
    const kept = Object.values(cache).flatMap(dir => fs.readdirSync(dir).map(file => path.basename(dir) + "/" + file)).sort();
    if (!same(kept, keep)) failures.push("prune: the cache keeps " + JSON.stringify(kept));
    const keyring = path.join(repo, files.repositories[0].key);
    const keys = require("node:child_process").execFileSync("gpg", ["--homedir", fs.mkdtempSync(path.join(tmp, "gpg-")), "--show-keys", "--with-colons", keyring], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
    const primaries = keys.split("\n").filter((line, i, all) => line.startsWith("fpr:") && all[i - 1].startsWith("pub:")).map(line => line.split(":")[9]);
    if (!same(primaries, [PINNED]) || t.managerRow("verified-file").files.repositories[0].fingerprint !== PINNED) failures.push("key: the shipped key is not the pinned " + PINNED + ": " + primaries);
    return failures;
}

// The release-file source as the user meets it: stub curl, dpkg, dpkg-deb,
// dpkg-query and rpm, each answering what its man page states, over an
// asset written here; the version comparisons order as sort -V does. The
// shipped pins refuse a file of other bytes; a copy of the table whose pin
// names this asset's digest proves the accepted path, and the identity and
// architecture refusals behind it. Both read a copy of pkg-file.js, which
// a control edits through EDIT, [needle, replacement].
let releaseRuns = 0;
function verifyReleaseSource(tmp, edit = null) {
    const failures = [], cp = require("node:child_process"), crypto = require("node:crypto");
    const root = path.join(tmp, "release-" + ++releaseRuns), fix = path.join(root, "fix"), stubs = path.join(root, "stubs"), runtime = path.join(root, "runtime");
    for (const dir of [fix, stubs, runtime]) fs.mkdirSync(dir, { recursive: true, mode: 0o700 });
    const stub = (name, body) => fs.writeFileSync(path.join(stubs, name), "#!/bin/sh\n" + body + "\n", { mode: 0o755 });
    stub("curl", "for a; do [ \"$p\" = --output ] && o=$a; p=$a; done; cp -- \"$FIX/${p##*/}\" \"$o\" || exit 22");
    const sortV = "newest=$(printf '%s\\n%s\\n' \"$a\" \"$b\" | sort -V | tail -n 1)";
    stub("dpkg", "case $1 in --print-architecture) echo \"$ARCH\" ;; --compare-versions) [ \"$3\" = gt ] || exit 99; a=$2 b=$4; " + sortV
        + "; [ \"$a\" != \"$b\" ] && [ \"$newest\" = \"$a\" ] ;; *) exit 99 ;; esac");
    stub("dpkg-deb", "[ \"$1\" = --field ] || exit 99; printf 'Package: %s\\nVersion: %s\\nArchitecture: %s\\n' \"$ID_NAME\" \"$ID_VERSION\" \"$ID_ARCH\"");
    stub("dpkg-query", "[ \"$1\" = -W ] || exit 99; [ -n \"$INSTALLED\" ] || { echo \"dpkg-query: no packages found matching kendex\" >&2; exit 1; }; echo \"$STATE $INSTALLED\"");
    stub("rpm", "case $1 in -E) echo \"$ARCH\" ;; --eval) a=$(printf '%s' \"$2\" | sed -n 's/^%{lua:print(rpm.vercmp(\"\\([^\"]*\\)\",\"\\([^\"]*\\)\"))}$/\\1/p'); "
        + "b=$(printf '%s' \"$2\" | sed -n 's/^%{lua:print(rpm.vercmp(\"\\([^\"]*\\)\",\"\\([^\"]*\\)\"))}$/\\2/p'); [ -n \"$a\" ] || exit 99; " + sortV
        + "; if [ \"$a\" = \"$b\" ]; then echo 0; elif [ \"$newest\" = \"$a\" ]; then echo 1; else echo -1; fi ;; -qp) printf '%s %s %s\\n' \"$ID_NAME\" \"$ID_VERSION\" \"$ID_ARCH\" ;; -q) [ -n \"$INSTALLED\" ] || { echo \"package kendex is not installed\"; exit 1; }; echo \"$INSTALLED\" ;; *) exit 99 ;; esac");
    const PATH = process.env.PATH;
    const world = extra => Object.assign(process.env, { PATH: stubs + path.delimiter + PATH, FIX: fix, XDG_RUNTIME_DIR: runtime,
        ARCH: "amd64", ID_NAME: "kendex", ID_VERSION: "1.30.0", ID_ARCH: "amd64", INSTALLED: "", STATE: "installed" }, extra);
    // Two copies of the user's side and the table it reads: one with the
    // shipped pins, and one whose pins name the assets written here.
    const tree = name => {
        const at = path.join(root, name);
        for (const file of ["bin/lib/pkg-file.js", "bin/lib/judge-files.js", "bin/lib/qml-library.js", "shell/Core/PackageManagers.js"]) {
            fs.mkdirSync(path.join(at, path.dirname(file)), { recursive: true });
            // loads: bin/lib/judge-files.js bin/lib/pkg-file.js bin/lib/qml-library.js shell/Core/PackageManagers.js -- the controls copy the files they list
            fs.copyFileSync(path.join(__dirname, "..", file), path.join(at, file));
        }
        if (edit !== null) {
            const file = path.join(at, "bin/lib/pkg-file.js"), source = fs.readFileSync(file, "utf8");
            if (source.split(edit[0]).length !== 2) failures.push("release control: the text to replace is not named once");
            fs.writeFileSync(file, source.replace(edit[0], () => edit[1]));
        }
        return at;
    };
    const copy = tree("pinned"), shippedCopy = tree("shipped");
    const table = load(TABLE);
    let copied = fs.readFileSync(path.join(copy, "shell/Core/PackageManagers.js"), "utf8");
    for (const id of ["deb-file", "rpm-file"]) for (const asset of Object.values(table.managerRow(id).files.releases[0].assets)) {
        const bytes = "release asset " + asset.file + "\n";
        fs.writeFileSync(path.join(fix, asset.file), bytes);
        const digest = crypto.createHash("sha256").update(bytes).digest("hex");
        if (copied.split(asset.sha256).length !== 2) failures.push("release: the pin " + asset.sha256 + " is not named once");
        copied = copied.replace(asset.sha256, digest);
    }
    fs.writeFileSync(path.join(copy, "shell/Core/PackageManagers.js"), copied);
    const outcome = (owner, id) => {
        try { return owner.fetch(id, "kendex", fs.mkdtempSync(path.join(root, "f-"))); }
        catch (error) { return error.first === undefined ? { thrown: error.message } : error.first.split(" ")[0]; }
    };
    const shipped = require(path.join(shippedCopy, "bin/lib/pkg-file.js"));
    const pinned = require(path.join(copy, "bin/lib/pkg-file.js"));
    for (const [name, id, extra, owner, want] of [
        ["the shipped pin refuses other bytes", "deb-file", {}, shipped, "sha256=mismatch"],
        ["the shipped pin refuses other rpm bytes", "rpm-file", { ARCH: "x86_64", ID_ARCH: "x86_64" }, shipped, "sha256=mismatch"],
        ["an installed newer version is never replaced", "deb-file", { INSTALLED: "1.31.0" }, shipped, "version=older"],
        ["an architecture the release lacks", "deb-file", { ARCH: "i386" }, pinned, "release=unsupported"],
        ["a file of another package", "deb-file", { ID_NAME: "other" }, pinned, "identity=mismatch"],
        ["a file of another version", "rpm-file", { ARCH: "x86_64", ID_ARCH: "x86_64", ID_VERSION: "1.19.0" }, pinned, "identity=mismatch"],
        ["a file of another architecture", "deb-file", { ID_ARCH: "arm64" }, pinned, "identity=mismatch"],
        ["an unreadable installed version", "rpm-file", { ARCH: "x86_64", INSTALLED: "two words" }, pinned, "installed=unreadable"]
    ]) {
        world(extra);
        const got = outcome(owner, id);
        if (got !== want) failures.push("release: " + name + ": got " + JSON.stringify(got));
    }
    for (const [name, id, extra, file] of [["the pinned deb", "deb-file", {}, "kendex_1.30.0_amd64.deb"],
        ["the pinned arm64 deb over a removed one's configuration", "deb-file", { ARCH: "arm64", ID_ARCH: "arm64", INSTALLED: "1.30.0", STATE: "config-files" }, "kendex_1.30.0_arm64.deb"],
        ["the pinned rpm over an older install", "rpm-file", { ARCH: "aarch64", ID_ARCH: "aarch64", INSTALLED: "1.19.2" }, "kendex-1.30.0-1.aarch64.rpm"]]) {
        world(extra);
        const got = outcome(pinned, id);
        if (got?.filename !== file || got.name !== "kendex" || !fs.existsSync(got.fetched)) failures.push("release: " + name + " is not fetched: " + JSON.stringify(got));
    }
    // The check: an installed version older than the pin is an update, the
    // pin itself and a newer one are none, and nothing installed is unused.
    for (const [name, id, extra, status, stdout] of [["older deb", "deb-file", { INSTALLED: "1.19.0" }, 0, "kendex 1.19.0 -> 1.30.0\n"],
        ["current deb", "deb-file", { INSTALLED: "1.30.0" }, 1, ""], ["newer rpm", "rpm-file", { INSTALLED: "1.31.0" }, 1, ""],
        ["nothing installed", "rpm-file", {}, 2, ""], ["configuration alone", "deb-file", { INSTALLED: "1.19.0", STATE: "config-files" }, 2, ""]]) {
        world(extra);
        const r = cp.spawnSync(process.execPath, [path.join(__dirname, "..", "bin", "vgshell-pkg"), "file-check", id], { encoding: "utf8", env: process.env });
        if (r.status !== status || r.stdout !== stdout) failures.push("release check: " + name + ": got " + r.status + " " + JSON.stringify(r.stdout) + " " + r.stderr);
    }
    process.env.PATH = PATH;
    // The prune step keeps the new file and another package whose name
    // extends this one's, and removes the older file, for each format.
    for (const [id, keep, older] of [["deb-file", ["kendex_1.30.0_amd64.deb", "kendex-app_1.0_amd64.deb"], "kendex_1.19.0_amd64.deb"],
        ["rpm-file", ["kendex-1.30.0-1.x86_64.rpm", "kendex-app-1.0-1.x86_64.rpm"], "kendex-1.19.0-1.x86_64.rpm"]]) {
        const dir = path.join(root, "cache-" + id), files = table.managerRow(id).files;
        fs.mkdirSync(dir);
        for (const file of [...keep, older]) fs.writeFileSync(path.join(dir, file), "");
        const plan = table.filePlan(id, "update", [{ name: "kendex", fetched: "/u/f", filename: keep[0] }], () => true).plan;
        const prune = plan.steps[plan.steps.length - 1].map(arg => arg === files.dir ? dir : arg);
        cp.execFileSync(prune[0], prune.slice(1));
        const kept = fs.readdirSync(dir).sort();
        if (!same(kept, [...keep].sort())) failures.push("release prune " + id + ": the cache keeps " + JSON.stringify(kept));
        if (!same(plan.steps[0], ["install", "-D", "-m", "0600", "-o", "root", "-g", "root", "--", "/u/f", files.dir + "/" + keep[0]]))
            failures.push("release " + id + ": root copies the checked file first: " + JSON.stringify(plan.steps[0]));
    }
    return failures;
}

function verifyOutcomes(t) {
    const failures = [];
    for (const [name, manager, binary, status, stdout, want, stderr = "", unchecked] of OUTCOME_ROWS) {
        const found = t.checkFor(manager, binary);
        const r = found.check === undefined ? { error: "no query" } : t.checkOutcome(found.check, status, stdout, fixtureText(stderr));
        const got = r.error === undefined ? triples(r.packages) : r.error;
        if (!same(got, want) || r.unchecked !== unchecked) failures.push("outcome: " + name + ": got " + JSON.stringify(r));
    }
    return failures;
}

// Each control removes one rule's behaviour from a copy. A `rule:` copy
// plants a defect in the table and must meet that rule of tableErrors,
// since its plan rows would fail on any edited argv; a `table` copy is
// judged by the whole table suite; a `cli` copy runs the CLI rows from a
// tree whose other files are the repository's own. A sixth column names
// text one of the copy's failures must hold, for a control that proves one
// particular assertion can fail.
const CONTROLS = [
    ["table", "Auto update accepts cached credentials", TABLE, '"-n", "-k", "-u", "root"', '"-n", "-u", "root"'],
    ["table", "Auto update accepts alternate configuration", TABLE, '"/usr/bin/pacman", "-Syu", "--noconfirm"', '"/usr/bin/pacman", "-Syu", "--noconfirm", "--config", "/other"'],
    ["table", "paru's review inherits a sudo loop", TABLE, '["--review", "--nosudoloop", "--fm", reviewCommand, "--makepkg", buildCommand, "--nofailfast"]', '["--review", "--fm", reviewCommand, "--makepkg", buildCommand, "--nofailfast"]'],
    ["table", "an up-to-date package is skipped during repair", TABLE, 'reinstall: [["{bin}", "install", "--reinstall", "{names}"]],', 'reinstall: [["{bin}", "install", "{names}"]],'],
    ["rule:partial upgrade", "a pacman upgrade refreshes without upgrading", TABLE, "upgrade: [[\"{bin}\", \"-Syu\"]],", "upgrade: [[\"{bin}\", \"-Sy\"]],"],
    ["rule:elevation command", "a step elevates", TABLE, "[\"{bin}\", \"full-upgrade\"]", "[\"sudo\", \"{bin}\", \"full-upgrade\"]"],
    ["rule:brace", "a preview word holds an fzf placeholder", TABLE, "preview: [\"{bin}\", \"-Sii\", \"{name}\"]", "preview: [\"{bin}\", \"-Sii\", \"--x={q}\", \"{name}\"]"],
    ["rule:elevation command", "a picker's list elevates", TABLE, "list: [\"{bin}\", \"-Slq\"]", "list: [\"sudo\", \"{bin}\", \"-Slq\"]"],
    ["table", "a manager whose steps differ updates a package it must install", TABLE, "row.update !== null && JSON.stringify(row.update) === JSON.stringify(row.install))", "row.update !== null)"],
    ["table", "an owed plan drops its install steps", TABLE, "update.plan.steps = install.plan.steps.concat(update.plan.steps);", ""],
    ["table", "an owed plan of one step drops the missing packages", TABLE, "return plan(id, \"update\", outdated.concat(missing), onPath, undefined, config);", "return plan(id, \"update\", outdated, onPath, undefined, config);"],
    ["table", "an upgrade drops the packages it keeps out", TABLE, "for (var k = 0; k < kept.length; k++) argv.push(row.ignore, kept[k]);", ""],
    ["table", "a manager without the option keeps a package out", TABLE, "if (kept.length > 0 && found.row.ignore === null) return", "if (false) return"],
    ["table", "a kept package's name is not judged", TABLE, "var all = names.concat(kept);", "var all = names;"],
    ["table", "a picker keeps the binary placeholder", TABLE, "var fill = function (token) { return token === \"{bin}\" ? found.binary : token; };", "var fill = function (token) { return token; };"],
    ["table", "the elevation order changes", TABLE, "var ELEVATORS = [\"sudo\", \"doas\", \"run0\"];", "var ELEVATORS = [\"doas\", \"sudo\", \"run0\"];"],
    ["table", "run0's polkit authorization is kept", TABLE, "run0: { argv: [\"pkcheck\", \"--revoke-temp\"], unended: { stderr: \"Error getting session: \",\n        check: [\"pkcheck\", \"--action-id\", \"org.freedesktop.systemd1.manage-units\", \"--process\", \"{process}\"], unheld: [1, 2] } }", "run0: null"],
    ["table", "an authorized run0 check passes", TABLE, "unheld: [1, 2] } }", "unheld: [0, 1, 2] } }"],
    ["table", "a configured elevation command is ignored", TABLE, "        if (onPath(configured)) return { ok: true, command: configured };\n", ""],
    ["table", "ID_LIKE is ignored", TABLE, "    if (like !== null) {", "    if (false) {"],
    ["table", "a row with a release serves every release", TABLE, "    if (row.release === null) return true;", "    return true;"],
    ["table", "a row with a release serves through ID_LIKE", TABLE, "return token === osReleaseValue(text, \"ID\") && osReleaseValue(", "return osReleaseValue("],
    ["table", "a row with a release ignores the release's value", TABLE, " && osReleaseValue(text, row.release.key) === row.release.value;", ";"],
    ["table", "apt serves another Debian release", TABLE, "release: { key: \"VERSION_CODENAME\", value: \"forky\" }", "release: { key: \"VERSION_CODENAME\", value: \"trixie\" }"],
    ["table", "an overlay ignores the primary it requires", TABLE, "if (other.requires !== null && (primary === null || primary.id !== other.requires)) continue;", ""],
    ["table", "a name may start with a dash", TABLE, " && name.charAt(0) !== \"-\"", ""],
    ["table", "the first binary wins even when absent", TABLE, "if (onPath(row.binaries[i])) return row.binaries[i];", "return row.binaries[i];"],
    ["table", "a requirement's package ignores the primary's rank", TABLE, "return (found.primary === null ? [] : [found.primary]).concat(found.overlays, found.sources);", "return found.overlays.concat(found.sources, found.primary === null ? [] : [found.primary]);"],
    ["table", "a holder is ignored and the first listed manager wins", TABLE, "if (holder !== undefined && holder !== null && holder.path !== null && holder.owners !== undefined) {", "if (false) {"],
    ["table", "a holder matches the wrong package name", TABLE, "holder.owners[heldBy] === packages[heldBy]", "holder.owners[heldBy] !== null"],
    ["table", "a requirement's package is picked for an unmapped manager", TABLE, "if (Object.prototype.hasOwnProperty.call(packages, order[i].id))", "if (true)"],
    ["table", "a package two commands share is installed twice", TABLE, " && names.indexOf(picks[j].name) === -1) names.push", ") names.push"],
    ["table", "the primary's install names its manager", TABLE, "return (group.primary ? [] : [\"--manager\", group.manager]).concat(group.names);", "return [\"--manager\", group.manager].concat(group.names);"],
    ["table", "an overlay's install omits its manager", TABLE, "return (group.primary ? [] : [\"--manager\", group.manager]).concat(group.names);", "return group.names;"],
    ["table", "apt engine loses its argv boundary", TABLE, 'engineArchive: ["install", "--"]', 'engineArchive: ["install"]'],
    ["table", "nix is offered an install", TABLE, "installs: managerRow(order[i].id).install !== null", "installs: true"],
    ["table", "a signature sits beside the file pacman installs", TABLE, 'sigDir: "/var/cache/vgshell/pkgsig"', 'sigDir: "/var/cache/vgshell/pkgfile"'],
    ["table", "a mise update keeps the installed version", TABLE, "else if (step[j] === \"{names@latest}\") argv.push.apply(argv, names.map(function (name) { return name + \"@latest\"; }));", "else if (step[j] === \"{names@latest}\") argv.push.apply(argv, names);"],
    ["rule:update steps", "a manager that installs has no update", TABLE, "        // version.\n        update: [[\"{bin}\", \"upgrade\", \"{names}\"]],", "        // version.\n        update: null,"],
    ["table", "a removable name may start with a dash", TABLE, "if (query !== \"owner\" && !validName(value))", "if (query === \"installed\" && !validName(value))"],
    ["table", "a query's answer ignores its pattern", TABLE, "return m === null ? null : m[1];", "return stdout.split(\"\\n\")[0];"],
    ["table", "mise roots never hold a command", TABLE, "if (pathHolds(root, realPath)) return names[i];", "if (false) return names[i];"],
    ["table", "mise accepts an ambiguous active install", TABLE, "return active.length === 1 ?", "return active.length > 0 ?"],
    ["outcomes", "a failed probe discards its diagnostic", TABLE, 'var diagnostic = stderr.trim();', 'var diagnostic = "";'],
    ["outcomes", "paru drops timed-out lookups", TABLE, 'if (check.argv[0] === "paru") {', 'if (false) {'],
    ["outcomes", "an unlisted exit status is read as output", TABLE, "meaning === undefined || ", ""],
    ["table", "a query runs for a binary it does not name", TABLE, "if (c.binary !== null && c.binary !== binary) continue;", ""],
    ["table", "paru's ignored package is counted", TABLE, "if (f[4] === \"[ignored]\") continue;", "if (f[4] === \"[ignored]\") { packages.push({ name: f[0], old: f[1], new: f[3] }); continue; }"],
    ["table", "apt skips a line it cannot read", TABLE, "if (m === null) return unreadable(i);\n        packages.push({ name: m[1], old: m[3], new: m[2] });", "if (m === null) continue;\n        packages.push({ name: m[1], old: m[3], new: m[2] });"],
    ["table", "dnf 4 counts the obsoleting section", TABLE, "if (rows[i] === \"Obsoleting Packages\") break;", ""],
    ["table", "dnf5 accepts an unknown section", TABLE, "if (key !== \"upgrades\" && key !== \"obsoleting_packages\") return { ok: false, error: \"unparseable key=\" + key };", ""],
    ["table", "flatpak reads a title row", TABLE, " || /\\s/.test(f[0] + f[1])", ""],
    ["table", "mise accepts a tool without a latest version", TABLE, "typeof t.latest !== \"string\" || ", ""],
];

let failed = false;
const report = (label, failures) => {
    for (const f of failures) console.log("  FAIL  " + label + ": " + f);
    if (failures.length > 0) failed = true;
};

function runControl(tmp, control, index) {
    const [kind, label, file, needle, replacement] = control;
    const source = fs.readFileSync(file, "utf8");
    const count = source.split(needle).length - 1;
    if (count !== 1) {
        report("control", [label + ": the text to replace occurs " + count + " times, not once"]);
        return;
    }
    const mutant = path.join(tmp, index + "-PackageManagers.js");
    fs.writeFileSync(mutant, source.replace(needle, () => replacement));
    const failures = kind === "outcomes" ? verifyOutcomes(load(mutant)) : kind === "table" ? verifyTable(load(mutant)) : tableErrors(load(mutant)).filter(f => f.includes(kind.slice("rule:".length)));
    if (failures.length === 0) report("control", [label + ": the suite passed on a copy without that rule"]);
}

function main() {
    const tmp = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "vgshell-pkg-table-")));
    try {
        report("table", verifyTable(load(TABLE)));
        report("file source", verifyFileSource(tmp));
        report("release source", verifyReleaseSource(tmp));
        // Each control removes one of pkg-file.js's release guards from the
        // copies verifyReleaseSource reads, and the row that guard holds
        // must fail.
        for (const [label, needle, row] of [
            ["release sha256", '    if (crypto.createHash("sha256").update(fs.readFileSync(fetched)).digest("hex") !== asset.sha256)\n', "the shipped pin refuses other bytes"],
            ["release identity", '    if (tool(format.identity(fetched), "identity=unreadable name=" + name, other) !== format.expected(release, arch))\n', "a file of another package"],
            ["release downgrade", '    if (current !== null && newer(id, current, release.version))\n', "an installed newer version is never replaced"]]) {
            const failures = verifyReleaseSource(tmp, [needle, "    if (false)\n"]);
            if (failures.some(failure => failure.includes("release control:"))) report("control", [label + ": the text to replace is not named once"]);
            else if (!failures.some(failure => failure.includes(row))) report("control", [label + ": the release source passed on a copy without that guard"]);
        }
        CONTROLS.forEach((control, index) => runControl(tmp, control, index));
        if (failed) process.exitCode = 1;
        else console.log("test-vgshell-pkg-table: ok detect=" + DETECT_ROWS.length + " ids=" + ID_ROWS.length + " plans=" + PLAN_ROWS.length + " ignores=" + IGNORE_ROWS.length + " queries=" + QUERY_ROWS.length + " answers=" + ANSWER_ROWS.length + " pickers=" + PICKER_ROWS.length + " elevators=" + ELEVATOR_ROWS.length + " picks=" + PACKAGE_FOR_ROWS.length + " groups=" + INSTALL_GROUP_ROWS.length + " parses=" + PARSE_ROWS.length + " checks=" + CHECK_ROWS.length + " outcomes=" + OUTCOME_ROWS.length + " controls=" + CONTROLS.length);
    } finally {
        fs.rmSync(tmp, { recursive: true, force: true });
    }
}

main();
