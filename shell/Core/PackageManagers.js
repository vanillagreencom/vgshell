.pragma library

// The package managers VGS knows, one row each, and the pure decisions made
// over them: which managers a system has, the steps an install, an update, a
// removal or an upgrade takes, what a manager's update query printed, and the
// queries naming the package that owns a file and its installed version,
// and the dry run that says whether a package can be removed.
// No QML objects and no I/O, so bin/vgshell-pkg runs this file under node
// through bin/lib/qml-library.js, the one source D034 names, and
// PluginLogic.js imports it to judge a manifest's `requirements` (D035).
//
// A row:
//   id        the manager's name in every VGS file and command
//   role      "primary": the distribution's own manager, at most one per
//             system; "overlay": a second package source beside it;
//             "source": a user-level tool source
//   family    the os-release ID values a primary serves, matched against ID
//             and then each ID_LIKE token
//   release   null when the row serves every release of its family, else
//             { key, value }: the one release it serves, the os-release
//             assignment that release makes. Such a row matches ID alone,
//             never an ID_LIKE token, since a derivative's release field
//             names the derivative's own release.
//   requires  the primary an overlay only exists beside, or null
//   binaries  the commands that run the manager, preferred first; the first
//             one on PATH is the row's binary
//   elevate   whether install, update, remove and upgrade need root. No step names
//             an elevation command: `vgshell pkg run` puts one of ELEVATORS
//             before each step, in a terminal where the user answers the
//             prompt, and the shell process never elevates.
//   check     the unprivileged update queries, the first whose binary is
//             null or the row's binary answering: its argv, the meaning of
//             each exit status ("updates" or "rows": the parser's rows are
//             the updates; "none": there are none; "unused": the system
//             takes no package from the source, which then lists no row),
//             PARSERS and the seconds a run may take. An unlisted status is
//             a failure. null when no read-only query exists.
//   install, reinstall, update, remove, upgrade
//             the steps, each an argv template run in order; null when VGS
//             plans none for the manager. An update brings named packages
//             the manager already installed to its current version, and a
//             row has its steps exactly when it has install's.
//   ignore    the option that keeps one package out of an upgrade, put
//             with the package's name after each upgrade step once per
//             package; null when VGS keeps none out for the manager
//   owner     the query naming the package that owns a file, or null:
//             { argv, read }, argv a template taking "{path}" and read the
//             pattern whose first group is the package's name in the first
//             line the query prints; or { argv, roots: true } for a manager
//             that prints installed roots, which ownerAnswer matches to the
//             command path without I/O of its own
//   installed the query naming the installed version of the package a name
//             answers to, as the row's comment states where the manager
//             resolves more than package names, or null when VGS asks none
//             of the manager: { argv, read }, argv a template taking
//             "{name}" and read the pattern whose first group is the
//             upstream version, with no epoch and no packaging revision, in
//             the first line the query prints
//   removable the dry run of removing one package, or null when VGS asks
//             none of the manager: { argv }, argv a template taking
//             "{name}". It changes nothing, needs no root, and exits 0 only
//             when the package is installed and no other installed package
//             requires it.
//   picker    what `vgshell pkg install` and `remove` offer in fzf when no name
//             is given: { install, remove }, each null when VGS offers no
//             picker for the action, else { list, preview }. list prints
//             the packages, one per line, the name first; preview prints
//             one package's details and takes "{name}". Both only read.
// In a template "{bin}" is the row's binary, "{names}" the package names,
// "{names@latest}" each of them followed by `@latest`, "{name}" one package
// name, "{path}" an absolute file path and "{pkg}" bin/vgshell-pkg. A
// pacman-family sync that refreshes the databases always upgrades too:
// `-Syu`, never `-Sy` alone.
var MANAGERS = [
    {
        id: "pacman", role: "primary", family: ["arch"], release: null, requires: null, binaries: ["pacman"], elevate: true,
        // checkupdates first and next run on 2026-11-12 took 22.8 s and 1.2 s on a desktop
        // (pacman-contrib 1.13.1), 11.95 s and 1.30 s on a second test machine, and
        // 4.03 s and 1.02 s on a laptop. The desktop took 9.4 s and 1.1 s on 2026-11-11.
        check: [{ binary: null, argv: ["checkupdates"], exits: { "0": "updates", "2": "none" }, parser: "arrow", timeout: 120 }],
        install: [["{bin}", "-S", "--needed", "--", "{names}"]],
        // pacman(8): omitting --needed restores an up-to-date target.
        reinstall: [["{bin}", "-S", "--", "{names}"]],
        // pacman(8): --needed skips only a target that is up to date, so
        // the install step updates an older one to the version the
        // databases of the last upgrade hold.
        update: [["{bin}", "-S", "--needed", "--", "{names}"]],
        remove: [["{bin}", "-Rns", "--", "{names}"]],
        upgrade: [["{bin}", "-Syu"]],
        ignore: "--ignore",
        owner: { argv: ["{bin}", "-Qoq", "{path}"], read: /^(\S+)$/ },
        installed: { argv: ["{bin}", "-Q", "--", "{name}"], read: /^\S+ (?:[0-9]+:)?(\S+)-[^-\s]+$/ },
        removable: { argv: ["{bin}", "-Rs", "--print", "--", "{name}"] },
        // pacman(8) Query Options. The plant in VGS-2924 recorded
        // pacman -Qq -- vsys returning vsys-git on 2026-12-29.
        providers: { argv: ["pacman", "-Qq", "--"], exits: { "0": "names" } },
        foreign: { argv: ["pacman", "-Qmq"], exits: { "0": "names", "1": "none" } },
        picker: {
            install: { list: ["{bin}", "-Slq"], preview: ["{bin}", "-Sii", "{name}"] },
            remove: { list: ["{bin}", "-Qqe"], preview: ["{bin}", "-Qi", "{name}"] }
        }
    },
    {
        id: "aur", role: "overlay", family: [], release: null, requires: "pacman", binaries: ["paru", "yay"], elevate: false,
        // paru src/query.rs print_upgrade_list and yay print.go
        // printUpdateList return 1 silently when no upgrades exist.
        // This query and -Sua below operate on AUR targets only. A same-name
        // sync-repository entry cannot prove that an upgrade is official.
        // `paru -Qua --devel` on 2026-11-12 took 2.2 s and 1.5 s on a desktop (paru 2.2.0),
        // 1.18 s on a second test machine and 0.75 s on a laptop. On 2026-11-11 the desktop
        // took 15.2 s twice, hitting paru's 15 s git ls-remote limit on a devel source that did not answer.
        check: [{ binary: null, argv: ["{bin}", "-Qua"], origin: "aur", exits: { "0": "updates", "1": "none" }, parser: "arrow", timeout: 120 }],
        install: [["{bin}", "-S", "--needed", "--", "{names}"]],
        reinstall: [["{bin}", "-S", "--", "{names}"]],
        update: [["{bin}", "-S", "--needed", "--", "{names}"]],
        remove: [["{bin}", "-Rns", "--", "{names}"]],
        upgrade: [["{bin}", "-Sua"]],
        ignore: "--ignore",
        // AUR packages are pacman local database entries, so pacman, not
        // the AUR helper, owns the files they install.
        owner: { argv: ["pacman", "-Qoq", "{path}"], read: /^(\S+)$/ },
        installed: null,
        removable: null,
        // pacman's remove picker lists the AUR's packages too.
        picker: { install: { list: ["{bin}", "-Slqa"], preview: ["{bin}", "-Siia", "{name}"] }, remove: null }
    },
    // A verified file: one package of a named repository that pacman.conf
    // does not list, so its key never enters the system keyring, where it
    // would vouch for every package the key signs. bin/lib/pkg-file.js
    // fetches the file and its signature as the user and checks them
    // against the repository's key, which VGS ships; filePlan puts the
    // `files.steps` root checks before the -U steps and `files.prune`
    // after them. The check prints `arrow` lines and exits 2 while no
    // listed package is installed. `vgshell pkg run upgrade` takes the
    // packages the check offers newer and runs the update steps over them,
    // so the upgrade template only names the step for `vgshell pkg plan`.
    {
        id: "verified-file", role: "overlay", family: [], release: null, requires: "pacman", binaries: ["pacman"], elevate: true,
        check: [{ binary: null, argv: ["{pkg}", "file-check", "verified-file"], exits: { "0": "updates", "1": "none", "2": "unused" }, parser: "arrow", timeout: 120 }],
        install: [["{bin}", "-U", "--needed", "--", "{names}"]],
        reinstall: null,
        update: [["{bin}", "-U", "--needed", "--", "{names}"]],
        remove: null, upgrade: [["{bin}", "-U", "--needed", "--"]], ignore: null, owner: null, installed: null, removable: null,
        picker: { install: null, remove: null },
        // Root-owned copies the user cannot swap after the check, mode 0600
        // so a fetched file swapped for a link copies no secret readable to
        // all. The signature goes to its own folder: pacman 7.1.0 loads a
        // `.sig` beside a -U file and asks to import its key into the
        // system keyring (lib/libalpm/be_package.c:729-771); without one,
        // `LocalFileSigLevel = Optional` installs it unsigned.
        files: {
            kind: "verified", dir: "/var/cache/vgshell/pkgfile", sigDir: "/var/cache/vgshell/pkgsig",
            steps: [
                ["install", "-D", "-m", "0600", "-o", "root", "-g", "root", "--", "{fetched}", "{file}"],
                ["install", "-D", "-m", "0600", "-o", "root", "-g", "root", "--", "{fetchedSig}", "{sig}"],
                ["gpgv", "--keyring", "{key}", "--", "{sig}", "{file}"]
            ],
            // Once -U succeeded, the package's other cached files and their
            // signatures go. "{older}" matches `<name>-<pkgver>-<pkgrel>-
            // <arch>.pkg.tar.<ext>[.sig]`, none of which holds a hyphen, so
            // it never matches another package whose name extends this one.
            older: "{name}-[^-/]+-[^-/]+-[^-/]+\\.pkg\\.tar\\.[a-z0-9]+(\\.sig)?",
            prune: [["find", "{dir}", "{sigDir}", "-maxdepth", "1", "-type", "f", "-regextype", "posix-extended", "-regex", "{older}",
                "!", "-name", "{filename}", "!", "-name", "{sigName}", "-delete"]],
            // Each repository: its database's URL with "{arch}" for pacman's
            // Architecture, the key file in the install tree, the key's
            // primary fingerprint a signature must name, and the packages
            // VGS takes from it.
            repositories: [
                { name: "omarchy-edge", url: "https://pkgs.omarchy.org/edge/{arch}/omarchy.db", key: "config/keys/40DFB630FF42BCFFB047046CF0134EE680CAC571.gpg",
                    fingerprint: "40DFB630FF42BCFFB047046CF0134EE680CAC571", packages: ["gliff"] }
            ]
        }
    },
    // A release file: one package its upstream publishes only as a release
    // asset, which no repository apt or dnf reads holds, so a dependency on
    // it could not resolve. Each row pins one release of each package it
    // takes: its download address, version and, per architecture, the
    // asset's file and SHA-256. bin/lib/pkg-file.js downloads the asset for
    // this system's architecture as the user and refuses it unless its
    // SHA-256 is the pinned one and the package file names the package,
    // version and architecture pinned, all before any root step. Root then
    // copies it, mode 0600 as for a verified file, into a folder only root
    // writes, and the manager installs that copy, its dependencies from the
    // system's own repositories. No repository is added. The check prints
    // `arrow` lines for an installed package older than its pin and exits 2
    // while none is installed; an installed one newer than the pin is left
    // alone. kendex (D126): the v1.30.0 release assets, digests read from
    // the release on 2026-12-28 and checked against the downloaded files.
    {
        id: "deb-file", role: "overlay", family: [], release: null, requires: "apt", binaries: ["apt-get"], elevate: true,
        check: [{ binary: null, argv: ["{pkg}", "file-check", "deb-file"], exits: { "0": "updates", "1": "none", "2": "unused" }, parser: "arrow", timeout: 120 }],
        // apt-get(8): an argument holding a slash is a package file.
        install: [["{bin}", "install", "{names}"]],
        reinstall: null,
        update: [["{bin}", "install", "{names}"]],
        remove: null, upgrade: [["{bin}", "install"]], ignore: null, owner: null, installed: null, removable: null,
        picker: { install: null, remove: null },
        files: {
            kind: "release", format: "deb", dir: "/var/cache/vgshell/pkgfile",
            steps: [["install", "-D", "-m", "0600", "-o", "root", "-g", "root", "--", "{fetched}", "{file}"]],
            older: "{name}_[^_/]+_[^_/]+\\.deb",
            prune: [["find", "{dir}", "-maxdepth", "1", "-type", "f", "-regextype", "posix-extended", "-regex", "{older}", "!", "-name", "{filename}", "-delete"]],
            releases: [
                { name: "kendex", url: "https://github.com/vanillagreencom/kendex/releases/download/v1.30.0/", version: "1.30.0", assets: {
                    amd64: { file: "kendex_1.30.0_amd64.deb", sha256: "c81c25169f7fb147135b900c35f189e1843e6f086f5510157931d6997e60bae5" },
                    arm64: { file: "kendex_1.30.0_arm64.deb", sha256: "a0b4874325925106fea2134fd04fdec753f735906e57099c923bd10c4e9d810e" } } }
            ]
        }
    },
    {
        id: "rpm-file", role: "overlay", family: [], release: null, requires: "dnf", binaries: ["dnf5", "dnf"], elevate: true,
        check: [{ binary: null, argv: ["{pkg}", "file-check", "rpm-file"], exits: { "0": "updates", "1": "none", "2": "unused" }, parser: "arrow", timeout: 120 }],
        // dnf(8): install and upgrade take a local package file's path.
        install: [["{bin}", "install", "{names}"]],
        reinstall: null,
        update: [["{bin}", "upgrade", "{names}"]],
        remove: null, upgrade: [["{bin}", "upgrade"]], ignore: null, owner: null, installed: null, removable: null,
        picker: { install: null, remove: null },
        files: {
            kind: "release", format: "rpm", dir: "/var/cache/vgshell/pkgfile",
            steps: [["install", "-D", "-m", "0600", "-o", "root", "-g", "root", "--", "{fetched}", "{file}"]],
            older: "{name}-[^-/]+-[^-/]+\\.[a-z0-9_]+\\.rpm",
            prune: [["find", "{dir}", "-maxdepth", "1", "-type", "f", "-regextype", "posix-extended", "-regex", "{older}", "!", "-name", "{filename}", "-delete"]],
            releases: [
                { name: "kendex", url: "https://github.com/vanillagreencom/kendex/releases/download/v1.30.0/", version: "1.30.0", assets: {
                    x86_64: { file: "kendex-1.30.0-1.x86_64.rpm", sha256: "127d64719d6a68e8ef6ad7c0190393a532c9684fee77843f3619b929e6ad34b3" },
                    aarch64: { file: "kendex-1.30.0-1.aarch64.rpm", sha256: "1ebfb270c4af7f619af9dc9431d095030d484f8b474a0c4479a69616460c2bbc" } } }
            ]
        }
    },
    // apt lists what the package lists held at the last `apt update`, which
    // needs root, so the check never refreshes them. Debian 14 is the one
    // Debian release whose repositories meet the floor; its os-release and
    // sid's both set VERSION_CODENAME=forky and no VERSION_ID (podman,
    // docker.io/library/debian:forky and :sid, 2026-10-13).
    {
        id: "apt", role: "primary", family: ["debian"], release: { key: "VERSION_CODENAME", value: "forky" }, requires: null, binaries: ["apt-get"], elevate: true,
        check: [{ binary: null, argv: ["apt", "list", "--upgradable"], exits: { "0": "rows" }, parser: "apt", timeout: 120 }],
        install: [["{bin}", "install", "{names}"]],
        engineArchive: ["install", "--"],
        reinstall: [["{bin}", "install", "--reinstall", "{names}"]],
        // apt-get(8): install is also the target that upgrades an installed
        // package without upgrading every package.
        update: [["{bin}", "install", "{names}"]],
        remove: [["{bin}", "remove", "{names}"]],
        upgrade: [["{bin}", "update"], ["{bin}", "full-upgrade"]],
        ignore: null,
        owner: { argv: ["dpkg", "-S", "{path}"], read: /^([a-z0-9][a-z0-9+.-]*)(?::[a-z0-9-]+)?: / },
        installed: { argv: ["dpkg-query", "-W", "--showformat=${Version}\n", "--", "{name}"], read: /^(?:[0-9]+:)?(\S+?)(?:-[^-\s]+)?$/ },
        removable: null,
        picker: {
            install: { list: ["apt-cache", "pkgnames"], preview: ["apt-cache", "show", "{name}"] },
            remove: { list: ["apt-mark", "showmanual"], preview: ["dpkg", "-s", "{name}"] }
        }
    },
    {
        id: "dnf", role: "primary", family: ["fedora"], release: null, requires: null, binaries: ["dnf5", "dnf"], elevate: true,
        check: [
            { binary: "dnf5", argv: ["{bin}", "check-upgrade", "--json"], exits: { "0": "rows" }, parser: "dnf5", timeout: 120 },
            { binary: "dnf", argv: ["{bin}", "-q", "check-update"], exits: { "0": "none", "100": "updates" }, parser: "dnf", timeout: 120 }
        ],
        install: [["{bin}", "install", "{names}"]],
        reinstall: [["{bin}", "reinstall", "{names}"]],
        // dnf(8): upgrade with a package updates that package to the latest
        // version.
        update: [["{bin}", "upgrade", "{names}"]],
        remove: [["{bin}", "remove", "{names}"]],
        upgrade: [["{bin}", "upgrade"]],
        ignore: null,
        owner: { argv: ["rpm", "-qf", "--queryformat", "%{NAME}\n", "{path}"], read: /^(\S+)$/ },
        // dnf installs a name through the packages that provide it, and
        // every package provides its own name, so the installed query asks
        // by provide too. In Fedora 44 with nodejs22 installed, plain
        // `rpm -q` over nodejs exits 1, while this query prints 22.23.1 and
        // exits 0; over a name nothing provides it exits 1 (podman
        // fedora:44, 2026-11-03).
        installed: { argv: ["rpm", "-q", "--whatprovides", "--queryformat", "%{VERSION}\n", "--", "{name}"], read: /^(\S+)$/ },
        removable: null,
        // The format's `\n` is dnf's own escape: dnf5 prints only what the
        // format asks for, and dnf 4 adds a newline of its own, which leaves
        // a blank line the picker drops. -q keeps dnf 4's `Last metadata
        // expiration check` notice off stdout, where it would be listed.
        picker: {
            install: { list: ["{bin}", "-q", "repoquery", "--available", "--queryformat", "%{name}\\n"], preview: ["{bin}", "info", "{name}"] },
            remove: { list: ["{bin}", "-q", "repoquery", "--userinstalled", "--queryformat", "%{name}\\n"], preview: ["rpm", "-qi", "{name}"] }
        }
    },
    // A NixOS system changes through its own configuration, so VGS plans no
    // step and has no read-only update query for it.
    {
        id: "nix", role: "primary", family: ["nixos"], release: null, requires: null, binaries: ["nix"], elevate: false,
        check: null, install: null, reinstall: null, update: null, remove: null, upgrade: null, ignore: null, owner: null, installed: null, removable: null,
        picker: { install: null, remove: null }
    },
    {
        id: "flatpak", role: "overlay", family: [], release: null, requires: null, binaries: ["flatpak"], elevate: false,
        check: [{ binary: null, argv: ["{bin}", "remote-ls", "--updates", "--columns=application,branch"], exits: { "0": "rows" }, parser: "flatpak", timeout: 120 }],
        install: [["{bin}", "install", "{names}"]],
        reinstall: null,
        // flatpak-update(1): update with a ref updates that ref alone.
        update: [["{bin}", "update", "{names}"]],
        remove: [["{bin}", "uninstall", "{names}"]],
        upgrade: [["{bin}", "update"]],
        ignore: null,
        owner: null,
        installed: null,
        removable: null,
        picker: { install: null, remove: null }
    },
    // An upgrade is the user asking for current versions now, so it waives
    // mise's release-age cooldown; the check
    // waives it too, so it counts what the upgrade installs. An update is
    // the same ask for the named tools, and names `@latest`: `mise use
    // --global <tool>` answers `already installed` for a tool an older
    // version of which is installed, and `<tool>@latest` installs the
    // current one (`mise use --global --dry-run`, mise 2026.9.17 on host
    // cachy, 2026-10-10).
    {
        id: "mise", role: "source", family: [], release: null, requires: null, binaries: ["mise"], elevate: false,
        check: [{ binary: null, argv: ["env", "MISE_MINIMUM_RELEASE_AGE=0", "{bin}", "outdated", "--json"], exits: { "0": "rows" }, parser: "mise", timeout: 120 }],
        install: [["{bin}", "use", "--global", "{names}"]],
        reinstall: null,
        update: [["env", "MISE_MINIMUM_RELEASE_AGE=0", "{bin}", "use", "--global", "{names@latest}"]],
        remove: [["{bin}", "unuse", "--global", "{names}"]],
        upgrade: [["env", "MISE_MINIMUM_RELEASE_AGE=0", "{bin}", "upgrade"]],
        ignore: null,
        owner: { argv: ["{bin}", "ls", "--installed", "--json"], roots: true },
        installed: null,
        removable: null,
        picker: { install: null, remove: null }
    }
];

var ACTIONS = ["install", "reinstall", "update", "remove", "upgrade"];

// Qt repair must build even with a same-version archive in cache. Paru
// v2.2.0 install.rs and yay v12.5.7 installer.go both clean the source tree
// before extraction when KeepSrc is off.
var ENGINE_REBUILD_TARGET = "aur/vgshell-quickshell";
var ENGINE_REBUILD_FLAGS = {
    paru: ["--rebuild=yes", "--nokeepsrc"],
    yay: ["--rebuild", "--keepsrc=false"]
};

// The commands `vgshell pkg run` may put before a step of a row whose elevate
// is true, in the order it looks for them on PATH. They live outside the
// rows, so the table's steps stay free of any elevation command, and
// ConfigLogic.configError judges shell.json's `packages.elevate` against
// this list.
var ELEVATORS = ["sudo", "doas", "run0"];
// How to end the saved authorization each of ELEVATORS leaves for a later
// process of this user: { argv, unended }, or null where none outlives its
// caller. sudo(8) -k removes the terminal's timestamp. run0 asks polkit,
// whose auth_admin_keep authorization polkitd keeps for a session;
// pkcheck(1) --revoke-temp revokes the temporary authorizations of the
// caller's session. unended, when not null, names a drop that could not
// run, by the start of its stderr, and the check that then decides: argv,
// in which {process} stands for the caller as pid,start-time,uid, and the
// check's statuses that hold no authorization. pkcheck prints "Error
// getting session: %s" and exits 1 when the caller has no logind session
// (src/programs/pkcheck.c do_list_or_revoke_temp_authz), yet polkitd maps
// such a caller to the user's display session
// (polkitbackendsessionmonitor-systemd.c, sd_uid_get_display), where a
// run0 authorization can still be held. The check asks polkitd about the
// caller without user interaction: pkcheck exits 0 when authorized, 1
// when not authorized and 2 when it needs a challenge; 3 (dismissed), 126
// (arguments or setup) and 127 (check failed) read nothing (pkcheck.c main;
// https://raw.githubusercontent.com/polkit-org/polkit/main/src/programs/pkcheck.c,
// read 2026-11-12). run0 asks for org.freedesktop.systemd1.manage-units.
// OpenDoas keeps persist per parent process (timestamp.c timestamp_path
// names the record after getppid()), so another process cannot reuse it.
var CREDENTIAL_DROPS = {
    sudo: { argv: ["sudo", "-k"], unended: null },
    doas: null,
    run0: { argv: ["pkcheck", "--revoke-temp"], unended: { stderr: "Error getting session: ",
        check: ["pkcheck", "--action-id", "org.freedesktop.systemd1.manage-units", "--process", "{process}"], unheld: [1, 2] } }
};

// A package name is printable ASCII with no space, and never starts with a
// dash, so no manager reads it as an option.
var NAME_PATTERN = /^[!-~]{1,256}$/;
// A command is a bare file name looked up on PATH, never a path.
var COMMAND_PATTERN = /^[A-Za-z0-9_+][A-Za-z0-9._+-]{0,127}$/;

function managerRow(id) {
    for (var i = 0; i < MANAGERS.length; i++)
        if (MANAGERS[i].id === id) return MANAGERS[i];
    return null;
}

function validName(name) {
    return typeof name === "string" && NAME_PATTERN.test(name) && name.charAt(0) !== "-";
}

function validCommand(command) {
    return typeof command === "string" && COMMAND_PATTERN.test(command);
}

// The value os-release(5) assigns KEY, or null. A value may be quoted with
// double or single quotes; inside double quotes a backslash escapes `\`,
// `"`, `$` and a backtick. The last assignment wins, as in a shell.
function osReleaseValue(text, key) {
    var value = null;
    var lines = text.split("\n");
    for (var i = 0; i < lines.length; i++) {
        var m = /^([A-Z][A-Z0-9_]*)=(.*)$/.exec(lines[i].trim());
        if (m === null || m[1] !== key) continue;
        var raw = m[2];
        var quote = raw.charAt(0);
        if (raw.length >= 2 && (quote === "\"" || quote === "'") && raw.charAt(raw.length - 1) === quote) {
            raw = raw.slice(1, -1);
            if (quote === "\"") raw = raw.replace(/\\([\\"$`])/g, "$1");
        }
        value = raw;
    }
    return value;
}

// The system's os-release identifiers, most specific first: ID, then each
// ID_LIKE token in order. Empty for an empty or unknown file.
function osReleaseIds(text) {
    var out = [];
    var id = osReleaseValue(text, "ID");
    if (id !== null && id !== "") out.push(id);
    var like = osReleaseValue(text, "ID_LIKE");
    if (like !== null) {
        var tokens = like.split(/\s+/);
        for (var i = 0; i < tokens.length; i++)
            if (tokens[i] !== "" && out.indexOf(tokens[i]) < 0) out.push(tokens[i]);
    }
    return out;
}

// ROW's first binary ON_PATH answers true for, or null.
function binaryOf(row, onPath) {
    for (var i = 0; i < row.binaries.length; i++)
        if (onPath(row.binaries[i])) return row.binaries[i];
    return null;
}

// Whether primary ROW serves the system whose os-release text is TEXT
// through TOKEN, one of its identifiers: the row's family holds TOKEN, and
// a row with a release needs TOKEN to be the system's ID and the system to
// make the release's assignment.
function serves(row, text, token) {
    if (row.family.indexOf(token) < 0) return false;
    if (row.release === null) return true;
    return token === osReleaseValue(text, "ID") && osReleaseValue(text, row.release.key) === row.release.value;
}

// The system's managers: `{ primary, overlays, sources }`, each entry
// `{ id, binary }`, for the system whose os-release text is TEXT. The
// primary is the first row, taking the os-release identifiers in order,
// that serves one and whose binary is on PATH; null when none is. An
// overlay or source is present when its binary is, and an overlay that
// requires a primary only beside it.
function detect(text, onPath) {
    var osIds = osReleaseIds(text);
    var primary = null;
    for (var i = 0; i < osIds.length && primary === null; i++) {
        for (var j = 0; j < MANAGERS.length; j++) {
            var row = MANAGERS[j];
            if (row.role !== "primary" || !serves(row, text, osIds[i])) continue;
            var binary = binaryOf(row, onPath);
            if (binary !== null) {
                primary = { id: row.id, binary: binary };
                break;
            }
        }
    }
    var overlays = [];
    var sources = [];
    for (var k = 0; k < MANAGERS.length; k++) {
        var other = MANAGERS[k];
        if (other.role === "primary") continue;
        if (other.requires !== null && (primary === null || primary.id !== other.requires)) continue;
        var found = binaryOf(other, onPath);
        if (found === null) continue;
        (other.role === "overlay" ? overlays : sources).push({ id: other.id, binary: found });
    }
    return { primary: primary, overlays: overlays, sources: sources };
}

// The managers of FOUND, detect's answer, in the order a requirement's
// package is picked from them: the primary, then each overlay, then each
// source.
function managersInOrder(found) {
    return (found.primary === null ? [] : [found.primary]).concat(found.overlays, found.sources);
}

// The package that provides one requirement on this system, as `{ manager,
// name }`: when HOLDER, `vgshell-pkg detect --json --holders`'s fact for a
// command, says one present manager owns the command path and PACKAGES maps
// that manager to the same package, that manager wins. Otherwise the first
// manager of FOUND, detect's answer, taken primary, then each overlay, then
// each source, that PACKAGES maps to a name wins; null when it maps none of
// them. PACKAGES is a requirement's `packages`, manager ids to package
// names, as PluginLogic.requirementsError accepts it.
function packageFor(packages, found, holder) {
    var order = managersInOrder(found);
    if (holder !== undefined && holder !== null && holder.path !== null && holder.owners !== undefined) {
        for (var h = 0; h < order.length; h++) {
            var heldBy = order[h].id;
            if (Object.prototype.hasOwnProperty.call(packages, heldBy) && holder.owners[heldBy] === packages[heldBy])
                return { manager: heldBy, name: packages[heldBy] };
        }
    }
    for (var i = 0; i < order.length; i++)
        if (Object.prototype.hasOwnProperty.call(packages, order[i].id))
            return { manager: order[i].id, name: packages[order[i].id] };
    return null;
}

// The machine architecture a picked AUR recipe excludes, or null when
// compatible or unread. Only recipe facts from vgshell-pkg availability
// can refuse an offer; missing metadata leaves the existing offer intact.
// PKGBUILD(5), arch: `any` needs no architecture-specific build.
// https://man.archlinux.org/man/PKGBUILD.5.en#arch
function unavailableArchitecture(pick, found) {
    if (pick === null || pick.manager !== "aur" || found === null || found === undefined) return null;
    var metadata = found.aurAvailability;
    if (metadata === undefined || metadata === null || typeof metadata.machine !== "string" || metadata.machine === ""
        || metadata.packages === null || typeof metadata.packages !== "object") return null;
    var fact = metadata.packages[pick.name];
    if (fact === undefined || fact === null || fact.error !== undefined || !Array.isArray(fact.arches)
        || fact.arches.length === 0 || !fact.arches.every(function (arch) { return typeof arch === "string" && /^[A-Za-z0-9_]+$/.test(arch); })) return null;
    return fact.arches.indexOf("any") === -1 && fact.arches.indexOf(metadata.machine) === -1 ? metadata.machine : null;
}

// The packages that provide ROWS on this system, rows carrying a
// requirement's `packages`: `{ picks, groups }`. `picks` holds packageFor's
// pick from FOUND for each row, in order. `groups` holds one `{ manager,
// primary, names, installs }` per manager a pick names, in FOUND's order,
// primary first, then overlays, then sources: `names` each package once in
// the order the rows first pick it, excluding recipes known to reject this
// architecture, `primary` whether the manager is
// FOUND's primary, and `installs` whether its row has install steps, and so
// update steps. A manager without them, nix, changes the system through its
// own configuration, so its packages are added there by hand.
function installGroups(rows, found) {
    var holders = found.holders !== undefined ? found.holders : {};
    var picks = rows.map(function (row) { return packageFor(row.packages, found, row.name !== undefined && Object.prototype.hasOwnProperty.call(holders, row.name) ? holders[row.name] : null); });
    var order = managersInOrder(found);
    var groups = [];
    for (var i = 0; i < order.length; i++) {
        var names = [];
        for (var j = 0; j < picks.length; j++)
            if (picks[j] !== null && picks[j].manager === order[i].id && unavailableArchitecture(picks[j], found) === null && names.indexOf(picks[j].name) === -1) names.push(picks[j].name);
        if (names.length === 0) continue;
        groups.push({ manager: order[i].id, primary: order[i] === found.primary, names: names, installs: managerRow(order[i].id).install !== null });
    }
    return { picks: picks, groups: groups };
}

// The arguments after `vgshell pkg run install`, or `run update`, that
// install or update GROUP, one of installGroups' groups whose manager
// installs: `--manager <id>` for every manager but the primary, which
// `vgshell pkg run` takes by default, then the names.
function installArgs(group) {
    if (!group.installs)
        throw new Error("installArgs: manager " + group.manager + " has no install steps");
    return (group.primary ? [] : ["--manager", group.manager]).concat(group.names);
}

// Manager ID's row and the binary ON_PATH resolves: `{ ok: true, row,
// binary }`, or `{ ok: false, error }` for an unknown manager or one whose
// binaries are all absent.
function presentManager(id, onPath) {
    var row = managerRow(id);
    if (row === null) return { ok: false, error: "manager=" + id + " reason=unknown" };
    var binary = binaryOf(row, onPath);
    if (binary === null) return { ok: false, error: "manager=" + id + " reason=absent binaries=" + row.binaries.join(",") };
    return { ok: true, row: row, binary: binary };
}

// The steps ACTION takes for manager ID over NAMES, with the binary ON_PATH
// resolves: `{ ok: true, plan: { manager, binary, action, elevate, steps } }`
// or `{ ok: false, error }`, the error the keyed first line of a refusal.
// ACTION is one of ACTIONS and NAMES holds at least one name for install,
// reinstall, update and remove and none for upgrade; the caller refuses any other call as a
// bad invocation. IGNORED, absent or empty but for an upgrade, names the
// packages the upgrade keeps out, through the row's `ignore`: a manager
// without one refuses them as `manager=<id> option=ignore
// reason=unsupported`.
function plan(id, action, names, onPath, ignored, config) {
    var found = presentManager(id, onPath);
    if (!found.ok) return found;
    var template = found.row[action];
    if (action === "engine-rebuild") {
        template = null;
        if (id === "aur" && names.length === 1 && names[0] === ENGINE_REBUILD_TARGET)
            template = [["{bin}", "-S"].concat(ENGINE_REBUILD_FLAGS[found.binary], ["--", "{names}"])];
    }
    if (template === null) return { ok: false, error: "manager=" + id + " action=" + action + " reason=unsupported" };
    if (config !== undefined && ((id !== "pacman" && id !== "aur") || typeof config !== "string" || config.charAt(0) !== "/" || /[\u0000-\u001f\u007f]/.test(config)))
        return { ok: false, error: "manager=" + id + " option=config reason=unsupported" };
    var kept = ignored === undefined ? [] : ignored;
    if (kept.length > 0 && found.row.ignore === null) return { ok: false, error: "manager=" + id + " option=ignore reason=unsupported" };
    var all = names.concat(kept);
    for (var i = 0; i < all.length; i++)
        if (!validName(all[i])) return { ok: false, error: "name=" + JSON.stringify(all[i]) + " reason=grammar" };
    var binary = found.binary;
    var row = found.row;
    var steps = template.map(function (step) {
        var argv = [];
        for (var j = 0; j < step.length; j++) {
            if (step[j] === "{bin}") argv.push(binary);
            else if (step[j] === "{names}") argv.push.apply(argv, names);
            else if (step[j] === "{names@latest}") argv.push.apply(argv, names.map(function (name) { return name + "@latest"; }));
            else argv.push(step[j]);
        }
        if (config !== undefined) argv.splice(1, 0, "--config", config);
        for (var k = 0; k < kept.length; k++) argv.push(row.ignore, kept[k]);
        return argv;
    });
    return { ok: true, plan: { manager: id, binary: binary, action: action, elevate: row.elevate, steps: steps } };
}

// The steps that install MISSING and update OUTDATED for manager ID, each a
// list of one name or more, as plan answers: the update steps once over
// both lists where the row's install and update steps are the same, since
// such a step installs a package it does not find and brings one it finds
// to the current version; else the install steps over MISSING, then the
// update steps over OUTDATED, since an update step of dnf, flatpak or mise
// refuses or skips a package that is not installed.
function planOwed(id, missing, outdated, onPath, config) {
    var row = managerRow(id);
    if (row !== null && row.update !== null && JSON.stringify(row.update) === JSON.stringify(row.install))
        return plan(id, "update", outdated.concat(missing), onPath, undefined, config);
    var install = plan(id, "install", missing, onPath, undefined, config);
    if (!install.ok) return install;
    var update = plan(id, "update", outdated, onPath, undefined, config);
    if (!update.ok) return update;
    update.plan.steps = install.plan.steps.concat(update.plan.steps);
    return update;
}

// The steps ACTION, install or update, takes for file row ID, a verified
// file or a release file, over FILES, each `{ name, fetched, filename }`
// and for a verified file `fetchedSig` and `key`, that bin/lib/pkg-file.js
// checked as the user: each file's `files.steps`, then plan's steps over
// the root-owned copies, then each file's `files.prune`, as plan answers;
// IGNORED and CONFIG are plan's.
function filePlan(id, action, files, onPath, ignored, config) {
    var spec = managerRow(id).files;
    var copies = files.map(function (f) { return spec.dir + "/" + f.filename; });
    var r = plan(id, action, copies, onPath, ignored, config);
    if (!r.ok) return r;
    var before = [], after = [];
    files.forEach(function (f, i) {
        var fill = { "{fetched}": f.fetched, "{fetchedSig}": f.fetchedSig, "{file}": copies[i], "{sig}": spec.sigDir + "/" + f.filename + ".sig", "{key}": f.key,
            "{dir}": spec.dir, "{sigDir}": spec.sigDir, "{filename}": f.filename, "{sigName}": f.filename + ".sig",
            "{older}": ".*/" + spec.older.replace("{name}", f.name.replace(/[.+*?^$()|[\]{}\\]/g, "\\$&")) };
        var filled = function (step) { return step.map(function (token) { return Object.prototype.hasOwnProperty.call(fill, token) ? fill[token] : token; }); };
        before = before.concat(spec.steps.map(filled));
        after = after.concat(spec.prune.map(filled));
    });
    r.plan.steps = before.concat(r.plan.steps, after);
    return r;
}

// The words each AUR helper takes to build without package tests, put
// before the `--` that ends a step's options. paru(8) has its own
// --nocheck; yay(8) --mflags hands makepkg flags on, and makepkg(8)
// --nocheck skips check() and its checkdepends. Neither is a source
// integrity option, and a helper applies them to every recipe it builds
// in the run, a dependency's included.
var SKIP_TESTS = { paru: ["--nocheck"], yay: ["--mflags", "--nocheck"] };
// paru v2.1.0 (300f76a4) src/install.rs:179-209 retains the cached
// .SRCINFO even after downloading its replacement. :815-822 drops devel
// info absent from that snapshot. --gendb reads the downloaded .SRCINFO
// and adds only missing bases (src/devel.rs:121-126,153-161,204-210),
// preserving other tracked commits after a recipe gains a git source.
var PARU_TRACKING = ["--gendb"];

function parseBuildOrder(text) {
    var packages = [];
    var rows = lines(text.replace(/\r\n/g, "\n"));
    for (var i = 0; i < rows.length; i++) {
        var row = /^(REPO|AUR) (TARGET|DEP|MAKE) (\S+) ([A-Za-z0-9@_+.-]+(?: [A-Za-z0-9@_+.-]+)*)$/.exec(rows[i]);
        if (row === null || (row[1] === "REPO" && row[4].indexOf(" ") >= 0)
            || (row[1] === "AUR" && !/^[A-Za-z0-9@_+.-]+$/.test(row[3]))) return unreadable(i);
        row[4].split(" ").forEach(function (name) { packages.push({ origin: row[1], kind: row[2], base: row[3], name: name }); });
    }
    return { ok: true, packages: packages };
}

// REVISIT(D133): paru v2.2.0 runs FileManager over the clones it then builds, after fetching
// and before Accept changes (src/install.rs:1127-1176,1683-1706,1812-1902).
// --review and --nosudoloop override the owner's SkipReview and SudoLoop.
// REVISIT(D155): --makepkg puts the review's build guard in place of
// makepkg, so a base the review skipped is never built while paru builds
// the rest; --nofailfast overrides FailFast, which would stop the build at
// the first refused base (paru 2.2.0 install.rs:866-883).
// yay has no file-manager review hook and keeps its own review menus.
function reviewedBuild(plan, reviewCommand, skipReview, config, buildCommand) {
    if (plan.manager !== "aur" || plan.binary !== "paru" || plan.action === "remove") return plan;
    if (skipReview !== true && (typeof reviewCommand !== "string" || reviewCommand === ""))
        throw new Error("reviewedBuild: paru review command is missing");
    if (skipReview !== true && (typeof buildCommand !== "string" || buildCommand === ""))
        throw new Error("reviewedBuild: paru build guard command is missing");
    var options = skipReview === true ? ["--skipreview"] : ["--review", "--nosudoloop", "--fm", reviewCommand, "--makepkg", buildCommand, "--nofailfast"];
    plan.steps.forEach(function (step) {
        var start = step[1] === "--config" ? 3 : 1;
        step.splice.apply(step, [start, 0].concat(options, ["--batchinstall"]));
    });
    plan.steps.push([plan.binary].concat(config === undefined ? [] : ["--config", config], PARU_TRACKING));
    return plan;
}

// Attended upgrades take a snapshot before replacing system packages.
function systemUpgrade(managers) {
    return !!(managers && managers.primary) && managerRow(managers.primary.id).upgrade !== null;
}

// The detached presenter must match the grant's one absolute command.
// Neither PATH nor an attended plan's exclusions or config can widen it.
function autoSystem(managers) {
    if (!managers || !managers.primary || managers.primary.id !== "pacman")
        return { ok: false, error: "auto-update=system-unavailable" };
    return { ok: true, argv: ["/usr/bin/sudo", "-n", "-k", "-u", "root", "--", "/usr/bin/pacman", "-Syu", "--noconfirm"] };
}

// The steps of bin/lib/pkg-prepare.js: Auto update's builds ahead of a press
// and the press that installs them. paru -Po reads bare names; -G and -S take
// the AUR's own package by aur/NAME. makepkg(8) gets no -s and no -i, so it
// installs nothing and ends when a dependency is missing; -C empties a
// build folder that makepkg.conf's BUILDDIR kept. setpriv(1)'s
// no_new_privs makes sudo fail when the build calls it. The install downloads
// the recipe again and puts GUARD in makepkg's place. It alone passes paru's
// --noconfirm, so --nouseask keeps paru from removing a conflicting package
// unasked. NODEVEL leaves paru's saved commit alone (paru 2.2.1
// install.rs:849-854), so a source that moved on stays listed as an update.
function prepareStep(step, names, guard, nodevel) {
    if (step === "order") return ["paru", "-Po", "--"].concat(names);
    // pacman -T prints the dependencies nothing installed meets, exit 127.
    if (step === "info") return ["bsdtar", "-xOqf", names[0], ".PKGINFO"];
    if (step === "missing") return ["pacman", "-T", "--"].concat(names);
    if (step === "build") return ["setpriv", "--no-new-privs", "--", "makepkg", "-C", "--noconfirm"];
    var aur = names.map(function (name) { return "aur/" + name; });
    if (step === "recipe") return ["paru", "-G", "--"].concat(aur);
    if (step !== "install") throw new Error("prepareStep: unknown step " + step);
    return ["paru", "-S", "--redownload=yes", "--skipreview", "--noconfirm", "--nouseask", "--nosudoloop"]
        .concat(nodevel ? ["--nodevel"] : [], ["--makepkg", guard, "--"], aur);
}

// The helper bootstrap's build of paru's recipe, in the tree the package
// owner cloned: makepkg(8) -s installs its build dependencies and -i the
// built package, each asking sudo for itself.
var BOOTSTRAP_BUILD = ["makepkg", "-si"];

// The one step that builds NAME again for manager ID's ACTION without
// package tests: plan's step over NAME alone with the helper's SKIP_TESTS
// words before its `--`, as plan answers; an upgrade's failed package is
// built as an update of it alone. Only the AUR builds from a recipe, so
// another manager or a removal refuses as
// `manager=<id> action=<action> retry=unsupported`, and a helper without
// SKIP_TESTS words as `helper=<binary> retry=unsupported`.
function retryPlan(id, action, name, onPath, config) {
    if (id !== "aur" || ["install", "reinstall", "update", "upgrade", "engine-rebuild"].indexOf(action) === -1)
        return { ok: false, error: "manager=" + id + " action=" + action + " retry=unsupported" };
    var r = plan(id, action === "upgrade" ? "update" : action, [name], onPath, undefined, config);
    if (!r.ok) return r;
    if (!Object.prototype.hasOwnProperty.call(SKIP_TESTS, r.plan.binary))
        return { ok: false, error: "helper=" + r.plan.binary + " retry=unsupported" };
    var step = r.plan.steps[0];
    var end = step.indexOf("--");
    if (r.plan.steps.length !== 1 || end === -1)
        throw new Error("retryPlan: " + id + " " + action + " is not one step with --");
    step.splice.apply(step, [end, 0].concat(SKIP_TESTS[r.plan.binary]));
    return r;
}

// The bootstrap build's argv, with makepkg(8)'s --nocheck for its one
// retry without package tests.
function bootstrapBuild(skipTests) {
    return BOOTSTRAP_BUILD.concat(skipTests ? ["--nocheck"] : []);
}

// The elevation command a run puts before its steps: CONFIGURED, shell.json's
// `packages.elevate` as configError accepted it, or undefined when unset.
// `{ ok: true, command }` with CONFIGURED when ON_PATH finds it, or else the
// first of ELEVATORS it finds; `{ ok: false, error }` for a configured
// command that is absent or when none is found.
function elevator(configured, onPath) {
    if (configured !== undefined) {
        if (ELEVATORS.indexOf(configured) === -1)
            throw new Error("elevator: packages.elevate " + JSON.stringify(configured) + " passed configError but is not one of " + ELEVATORS.join(", "));
        if (onPath(configured)) return { ok: true, command: configured };
        return { ok: false, error: "elevate=" + configured + " reason=absent source=packages.elevate" };
    }
    for (var i = 0; i < ELEVATORS.length; i++)
        if (onPath(ELEVATORS[i])) return { ok: true, command: ELEVATORS[i] };
    return { ok: false, error: "elevate=none candidates=" + ELEVATORS.join(",") };
}

// Manager ID's picker for ACTION, install or remove, with "{bin}" the binary
// ON_PATH resolves: `{ ok: true, list, preview }`, preview keeping "{name}"
// for the caller to fill, or `{ ok: false, error }` for an unknown or absent
// manager and `manager=<id> picker=<action> reason=unsupported` for one the
// table offers no picker for.
function pickerFor(id, action, onPath) {
    var found = presentManager(id, onPath);
    if (!found.ok) return found;
    var spec = found.row.picker[action];
    if (spec === null) return { ok: false, error: "manager=" + id + " picker=" + action + " reason=unsupported" };
    var fill = function (token) { return token === "{bin}" ? found.binary : token; };
    return { ok: true, list: spec.list.map(fill), preview: spec.preview.map(fill) };
}

// The update parsers, one per output format a check's argv prints. Each maps
// the query's stdout to `{ ok: true, packages }`, each package
// `{ name, old, new }` with old null where the format names no installed
// version, or `{ ok: false, error }` naming the first line it cannot read.
// A line a format does not define is never skipped: a changed format fails
// the check rather than miscounting it.
var ANSI_FREE = /^[^\u001b]*$/;

function lines(text) {
    var out = text.split("\n");
    if (out.length > 0 && out[out.length - 1] === "") out.pop();
    return out;
}

function unreadable(index) {
    return { ok: false, error: "unparseable line=" + (index + 1) };
}

// `name old -> new`: checkupdates, `paru -Qua` and `yay -Qua`. paru marks a
// package pacman's IgnorePkg holds with ` [ignored]`, which the upgrade
// leaves alone, so it is not counted; yay adds the release's age as
// ` [3d4h]`.
function parseArrow(text) {
    var packages = [];
    var rows = lines(text);
    for (var i = 0; i < rows.length; i++) {
        var f = rows[i].split(" ");
        if (!ANSI_FREE.test(rows[i]) || f.length < 4 || f.length > 5 || f[2] !== "->" || f[0] === "" || f[1] === "" || f[3] === "")
            return unreadable(i);
        if (f.length === 5) {
            if (f[4] === "[ignored]") continue;
            if (!/^\[(?:\d+d(?:\d+h)?|\d+h(?:\d+m)?|\d+m)\]$/.test(f[4])) return unreadable(i);
        }
        packages.push({ name: f[0], old: f[1], new: f[3] });
    }
    return { ok: true, packages: packages };
}

// `apt list --upgradable`: a `Listing...` progress line, then
// `name/suite[,suite] new arch [upgradable from: old]`.
function parseApt(text) {
    var packages = [];
    var rows = lines(text);
    for (var i = 0; i < rows.length; i++) {
        if (/^Listing\.\.\.(?: Done)?$/.test(rows[i])) continue;
        var m = /^([^\s\/]+)\/\S+ (\S+) \S+ \[upgradable from: ([^\]\s]+)\]$/.exec(rows[i]);
        if (m === null) return unreadable(i);
        packages.push({ name: m[1], old: m[3], new: m[2] });
    }
    return { ok: true, packages: packages };
}

// `dnf -q check-update` (dnf 4): a blank line, then `name.arch evr repo`,
// where a name longer than its column pushes the rest of the row onto the
// next line. An `Obsoleting Packages` section may follow; its packages are
// already among the upgrades.
function parseDnf(text) {
    var packages = [];
    var rows = lines(text);
    var tokens = [];
    var first = -1;
    for (var i = 0; i < rows.length; i++) {
        if (rows[i] === "Obsoleting Packages") break;
        if (!ANSI_FREE.test(rows[i])) return unreadable(i);
        var words = rows[i].trim().split(/\s+/);
        if (words.length === 1 && words[0] === "") continue;
        for (var w = 0; w < words.length; w++) {
            if (tokens.length === 0) first = i;
            tokens.push(words[w]);
            if (tokens.length < 3) continue;
            var na = /^(.+)\.[^.]+$/.exec(tokens[0]);
            if (na === null) return unreadable(first);
            packages.push({ name: na[1], old: null, new: tokens[1] });
            tokens = [];
        }
    }
    if (tokens.length > 0) return unreadable(first);
    return { ok: true, packages: packages };
}

// `dnf5 check-upgrade --json` (dnf5 5.4.0 and later): an object whose
// `upgrades` array holds `{ name, arch, evr, repository }`. The
// `obsoleting_packages` section repeats upgrades, and an empty section is
// left out.
function parseDnf5(text) {
    var doc;
    try {
        doc = JSON.parse(text);
    } catch (e) {
        return { ok: false, error: "unparseable json" };
    }
    if (doc === null || typeof doc !== "object" || Array.isArray(doc)) return { ok: false, error: "unparseable json" };
    for (var key in doc)
        if (key !== "upgrades" && key !== "obsoleting_packages") return { ok: false, error: "unparseable key=" + key };
    var list = doc.upgrades === undefined ? [] : doc.upgrades;
    if (!Array.isArray(list)) return { ok: false, error: "unparseable key=upgrades" };
    var packages = [];
    for (var i = 0; i < list.length; i++) {
        var p = list[i];
        if (p === null || typeof p !== "object" || typeof p.name !== "string" || p.name === "" || typeof p.evr !== "string" || p.evr === "")
            return { ok: false, error: "unparseable entry=" + i };
        packages.push({ name: p.name, old: null, new: p.evr });
    }
    return { ok: true, packages: packages };
}

// `flatpak remote-ls --updates --columns=application,branch`: `app<TAB>branch`,
// with no title row when stdout is not a terminal. flatpak prints no
// version here, so the branch stands for the new one.
function parseFlatpak(text) {
    var packages = [];
    var rows = lines(text);
    for (var i = 0; i < rows.length; i++) {
        var f = rows[i].split("\t");
        if (f.length !== 2 || f[0] === "" || f[1] === "" || /\s/.test(f[0] + f[1])) return unreadable(i);
        packages.push({ name: f[0], old: null, new: f[1] });
    }
    return { ok: true, packages: packages };
}

// Both mise queries return an object keyed by tool.
function miseDocument(text) {
    try {
        var doc = JSON.parse(text);
        return doc !== null && typeof doc === "object" && !Array.isArray(doc) ? doc : null;
    } catch (e) {
        return null;
    }
}

// `mise outdated --json`: each `{ current, latest, ... }`, current null
// for a tool not yet installed.
function parseMise(text) {
    var doc = miseDocument(text);
    if (doc === null) return { ok: false, error: "unparseable json" };
    var packages = [];
    for (var tool in doc) {
        var t = doc[tool];
        if (t === null || typeof t !== "object" || typeof t.latest !== "string" || (t.current !== null && typeof t.current !== "string"))
            return { ok: false, error: "unparseable tool=" + tool };
        packages.push({ name: tool, old: t.current, new: t.latest });
    }
    return { ok: true, packages: packages };
}

var PARSERS = {
    arrow: parseArrow, apt: parseApt, dnf: parseDnf, dnf5: parseDnf5,
    flatpak: parseFlatpak, mise: parseMise
};

// The update query manager ID runs with BINARY, the row's binary:
// `{ check: { argv, exits, parser, timeout } }` with "{bin}" filled in, or
// `{ skipped: "no-check" }` when the row has no query for the binary.
function checkFor(id, binary) {
    var row = managerRow(id);
    var variants = row === null || row.check === null ? [] : row.check;
    for (var i = 0; i < variants.length; i++) {
        var c = variants[i];
        if (c.binary !== null && c.binary !== binary) continue;
        var argv = c.argv.map(function (token) { return token === "{bin}" ? binary : token; });
        var found = { check: { argv: argv, exits: c.exits, parser: c.parser, timeout: c.timeout } };
        if (c.origin !== undefined) found.origin = c.origin;
        return found;
    }
    return { skipped: "no-check" };
}

// What CHECK's run printed means: `{ packages, unchecked? }`, `{ unused: true }` for a
// source the system uses for no package, or `{ error }`. STATUS is
// the exit status; STDOUT and STDERR are the query's two output streams.
// A nonzero status with diagnostics cannot mean a successful empty query.
function checkOutcome(check, status, stdout, stderr) {
    var meaning = check.exits[String(status)];
    var diagnostic = stderr.trim();
    var unchecked = 0;
    // paru v2.2.1 src/devel.rs ls_remote and src/lib.rs print_error:
    // -Qua reports each timed-out lookup on stderr with only its URL.
    // Count lookups, never store URLs. Drop this reading when paru reports
    // incomplete results directly (VGS-2934).
    if (check.argv[0] === "paru") {
        diagnostic = diagnostic.split("\n").filter(function (line) {
            if (!/^error: timed out looking for devel update: [a-zA-Z][a-zA-Z0-9+.\-]*:\/\/.+/.test(line)) return true;
            unchecked++;
            return false;
        }).join("\n").trim();
    }
    if (meaning === undefined || (status !== 0 && diagnostic !== ""))
        return { error: "exit=" + status + (diagnostic === "" ? "" : " stderr=" + diagnostic) };
    if (meaning === "unused") return { unused: true };
    var parsed = meaning === "none" ? { ok: true, packages: [] } : PARSERS[check.parser](stdout);
    if (!parsed.ok) return { error: parsed.error };
    return unchecked > 0 ? { packages: parsed.packages, unchecked: unchecked } : { packages: parsed.packages };
}

function installedPartsQueries(names) {
    var row = managerRow("pacman");
    if (!names.length || !names.every(validName)) return null;
    return [row.providers.argv.concat(names), row.foreign.argv.slice()];
}

function installedPartsAnswer(query, result) {
    var meaning = managerRow("pacman")[query].exits[result.status];
    if (result.error || result.signal || result.stderr || !meaning || typeof result.stdout !== "string") return null;
    if (meaning === "none") return result.stdout === "" ? [] : null;
    var names = result.stdout.trim().split("\n");
    return names.every(validName) ? names : null;
}

var QUERIES = ["owner", "installed", "removable"];

// The argv of manager ID's QUERY, one of QUERIES, over VALUE: an absolute
// file path for owner, one package name for installed and removable.
// `{ ok: true, argv }` or `{ ok: false, error }`, the error the keyed first
// line of a refusal.
// "{bin}" is the binary ON_PATH resolves.
function queryArgv(id, query, value, onPath) {
    var row = managerRow(id);
    if (row === null) return { ok: false, error: "manager=" + id + " reason=unknown" };
    var spec = row[query];
    if (spec === null) return { ok: false, error: "manager=" + id + " query=" + query + " reason=unsupported" };
    var placeholder = query === "owner" ? "{path}" : "{name}";
    if (query === "owner" && (typeof value !== "string" || value.charAt(0) !== "/"))
        return { ok: false, error: "path=" + JSON.stringify(value) + " reason=relative" };
    if (query !== "owner" && !validName(value)) return { ok: false, error: "name=" + JSON.stringify(value) + " reason=grammar" };
    var needsBinary = spec.argv.indexOf("{bin}") >= 0;
    var binary = needsBinary ? binaryOf(row, onPath) : null;
    if (needsBinary && binary === null)
        return { ok: false, error: "manager=" + id + " reason=absent binaries=" + row.binaries.join(",") };
    var argv = spec.argv.map(function (token) {
        if (token === "{bin}") return binary;
        if (token === placeholder) return value;
        return token;
    });
    return { ok: true, argv: argv };
}

function pathHolds(root, file) {
    if (typeof root !== "string" || root === "" || typeof file !== "string" || file === "") return false;
    var normalized = root.charAt(root.length - 1) === "/" ? root : root + "/";
    return file === root || file.indexOf(normalized) === 0;
}

function miseToolCommand(tool) {
    var slash = tool.lastIndexOf("/");
    var colon = tool.lastIndexOf(":");
    var cut = Math.max(slash, colon);
    return cut < 0 ? tool : tool.slice(cut + 1);
}

// mise v2026.12.21 src/cli/ls.rs:264–316,620–643,799–831. The owner query
// includes inactive versions. null means absent, false means unreadable.
function miseActive(stdout, name) {
    var doc = miseDocument(stdout);
    if (doc === null) return false;
    if (!Object.prototype.hasOwnProperty.call(doc, name)) return null;
    var rows = doc[name];
    if (!Array.isArray(rows) || !rows.every(function (row) {
        return row && row.installed === true && typeof row.active === "boolean" &&
            typeof row.version === "string" && typeof row.install_path === "string" && row.install_path.charAt(0) === "/";
    })) return false;
    var active = rows.filter(function (row) { return row.active; });
    return active.length === 1 ? { version: active[0].version, install_path: active[0].install_path } : false;
}

// What manager ID's owner query printed for COMMAND_PATH and REAL_PATH,
// read as a package or tool name, or null when it names no owner. REALPATHOF
// is injected by the caller so this table stays pure. For mise,
// `install_path` roots the real executables; Unix shims are symlinks to the
// mise binary (mise shims documentation, fetched 2026-10-10), so a command
// whose real path is the mise binary is held by the installed tool whose
// name matches the shim command.
function ownerAnswer(id, stdout, commandPath, realPath, binaryPath, realpathOf) {
    var spec = managerRow(id).owner;
    if (spec === null) return null;
    if (spec.roots !== true) return queryAnswer(id, "owner", stdout);
    var doc = miseDocument(stdout);
    if (doc === null) return null;
    if (typeof realpathOf !== "function") return null;
    var command = typeof commandPath === "string" ? commandPath.split("/").pop() : "";
    var binaryReal = realpathOf(binaryPath);
    var names = Object.keys(doc);
    for (var i = 0; i < names.length; i++) {
        var rows = doc[names[i]];
        if (!Array.isArray(rows)) return null;
        for (var j = 0; j < rows.length; j++) {
            var installPath = rows[j] !== null && typeof rows[j] === "object" ? rows[j].install_path : null;
            if (typeof installPath !== "string") return null;
            var root = realpathOf(installPath);
            if (pathHolds(root, realPath)) return names[i];
            if (binaryReal !== null && realPath === binaryReal && (names[i] === command || miseToolCommand(names[i]) === command)) return names[i];
        }
    }
    return null;
}

// What manager ID's QUERY, owner or installed, printed, read: the first
// group of its pattern in the first line of STDOUT, or null when that line
// does not match. The removable query answers by its exit status alone.
function queryAnswer(id, query, stdout) {
    var spec = managerRow(id)[query];
    if (spec.read === undefined) return null;
    var m = spec.read.exec(stdout.split("\n")[0]);
    return m === null ? null : m[1];
}
