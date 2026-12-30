#!/usr/bin/env node
// The effective pacman configuration selected by a pacman-family command.
// argv wins, then the helper's own configuration. For paru it also prints
// chroot, whether the step builds under paru's Chroot setting: argv's last
// --chroot or --nochroot, else paru.conf's [options] Chroot; null when an
// explicit --config spared the paru.conf read and that read failed.
// pkg-review reads config; Updates reads explicit to retain a custom
// command's --config when customMode recognizes its stripped words.
"use strict";
const fs = require("node:fs"), path = require("node:path");
const [helper, ...argv] = process.argv.slice(2);
const automatic = helper === "paru" && argv.length === 1 && argv[0] === "--auto";
function refuse(reason) { process.stderr.write("package-review: refused: " + reason + "\n"); process.exit(1); }
if (!helper) refuse("config=helper-missing");
    let original, chrootArg;
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === "--") break;
        if (argv[i] === "--config") {
            if (!argv[++i]) refuse("pacman-config=missing-value", 1);
            original = argv[i];
        } else if (argv[i].startsWith("--config=")) original = argv[i].slice(9);
        // paru 2.2.0 command_line.rs:359-365; the value names the chroot folder.
        else if (argv[i] === "--chroot" || argv[i].startsWith("--chroot=")) chrootArg = true;
        else if (argv[i] === "--nochroot") chrootArg = false;
    }
    const explicit = original !== undefined;
    let chroot, selected;
    if (original === undefined && path.basename(helper) === "yay") {
        // yay(8) exposes its effective settings through --currentconfig.
        const r = require("node:child_process").spawnSync(helper, ["--show", "--currentconfig"], { encoding: "utf8", cwd: process.env.HOME, timeout: 10000 });
        if (r.error || r.status !== 0) refuse("pacman-config=yay-unreadable", 1);
        try { original = JSON.parse(r.stdout).pacmanconf; } catch (_) { refuse("pacman-config=yay-unparseable", 1); }
        if (typeof original !== "string" || original === "") refuse("pacman-config=yay-missing-path", 1);
    }
    if (path.basename(helper) === "paru") {
        // paru.conf(5), config.rs: Include reads an exact path and carries
        // the current section through it. [bin] PacmanConf is a program.
        // config.rs:1106-1110: [options] Chroot, bare or with a folder.
        const optional = file => {
            try { fs.statSync(file); return file; } catch (e) { if (e.code === "ENOENT") return null; throw e; }
        };
        const active = new Set();
        const autoOptions = new Set(["SkipReview", "BottomUp", "TopDown", "Auto", "AurOnly", "SudoLoop",
            "Devel", "CleanAfter", "Provides", "PgpFetch", "BatchInstall", "NewsOnUpgrade", "InstallDebug",
            "Redownload", "Rebuild", "Sign", "KeepRepoCache", "FailFast", "KeepSrc", "SignDb", "PacmanConf",
            "DevelSuffixes", "IgnoreDevel", "CloneDir", "BuildDir", "DevelFile", "CompletionInterval",
            "AurUrl", "AurRpcUrl", "MaxInstall", "RemoveMake"]);
        // paru 2.2.1 config.rs:972–1000,1036–1132. Include carries its
        // section and flags append. Treat unknown directives as unreadable
        // rather than overwriting a hook, an elevator or a build option.
        function admit(key, value) {
            if (section === "options" && autoOptions.has(key) && (key !== "RemoveMake" || value === "no")) return;
            if (section === "bin") {
                if (["Pager", "Bat", "FileManager", "BatFlags", "FileManagerFlags"].includes(key)) return;
                if (key === "Sudo" && value === "sudo") return;
                if (key === "MFlags" && value && value.split(/\s+/).every(flag => ["--check", "--clean", "--cleanbuild", "--log"].includes(flag))) return;
            }
            refuse("auto-aur=setting directive=" + (key === "MFlags" && value?.includes("--nocheck") ? "MFlags--nocheck" : key));
        }
        let section = "";
        const read = file => {
            const absolute = path.resolve(process.env.HOME, file);
            if (active.has(absolute)) throw Object.assign(new Error("include cycle"), { cycle: true });
            active.add(absolute);
            for (const raw of fs.readFileSync(absolute, "utf8").split(/\r?\n/)) {
                const entry = raw.trim();
                if (!entry || entry.startsWith("#")) continue;
                const heading = /^\[([^\]]+)\]$/.exec(entry);
                if (heading) {
                    section = heading[1];
                    if (automatic && !["bin", "options"].includes(section)) refuse("auto-aur=unsupported-section");
                    continue;
                }
                const split = entry.indexOf("=");
                const key = (split === -1 ? entry : entry.slice(0, split)).trim(), value = split === -1 ? null : entry.slice(split + 1).trim();
                if (section === "options" && key === "Chroot") chroot = true;
                if (automatic && key !== "Include") admit(key, value);
                if (value === null) continue;
                if (key === "Include") read(value);
                else if (section === "options" && key === "PacmanConf" && !explicit) original = value;
            }
            active.delete(absolute);
        };
        try {
            const config = process.env.PARU_CONF !== undefined ? process.env.PARU_CONF
                : optional(path.join(process.env.XDG_CONFIG_HOME || path.join(process.env.HOME, ".config"), "paru", "paru.conf")) || optional("/etc/paru.conf");
            chroot = false;
            if (config !== null) {
                selected = path.resolve(process.env.HOME, config);
                if (automatic && /[\r\n#]/.test(selected)) refuse("auto-aur=config-path");
                read(config);
            }
            if (automatic) checkMakepkg(optional);
        } catch (e) {
            // An explicit --config never needed paru.conf for the path, so
            // only the Chroot answer is unread.
            if (explicit) chroot = null;
            else refuse(e.cycle ? "pacman-config=paru-include-cycle" : "pacman-config=paru-unreadable error=" + e.code, 1);
        }
        if (chrootArg !== undefined) chroot = chrootArg;
    }
    original = original === undefined ? "/etc/pacman.conf" : original;
    if (!original || /[\u0000-\u001f\u007f]/.test(original)) refuse("pacman-config=invalid-path", 1);
    process.stdout.write(JSON.stringify({config: path.resolve(process.env.HOME, original), explicit, ...(chroot === undefined ? {} : { chroot }),
        ...(automatic ? { selected: selected || null } : {})}) + "\n");

// makepkg.conf(5) sources the system file, its .d/*.conf and the first
// user file. Read only literal BUILDENV arrays. An unreadable override or
// shell expression is no evidence that check() is enabled.
function checkMakepkg(optional) {
    const home = process.env.HOME;
    const config = process.env.XDG_CONFIG_HOME || path.join(home, ".config");
    const system = "/etc/makepkg.conf";
    const extras = optional(system + ".d");
    const user = optional(path.join(config, "pacman/makepkg.conf")) || optional(path.join(home, ".makepkg.conf"));
    const files = [system];
    if (extras) files.push(...fs.readdirSync(extras).filter(name => name.endsWith(".conf") && !name.startsWith(".")).sort().map(name => path.join(extras, name)));
    if (user) files.push(user);
    let enabled = false;
    for (const file of files) {
        const text = fs.readFileSync(file, "utf8");
        for (const raw of text.split(/\r?\n/)) {
            const line = raw.trim();
            if (!line || line.startsWith("#")) continue;
            if (/^(?:source|\.|eval)\s/.test(line)) refuse("auto-aur=makepkg-config-unreadable");
            if (!line.includes("BUILDENV")) continue;
            const setting = /^BUILDENV=\(([ a-zA-Z0-9_!\t-]*)\)\s*(?:#.*)?$/.exec(line);
            if (!setting) refuse("auto-aur=makepkg-config-unreadable");
            const flags = setting[1].split(/\s+/);
            enabled = flags.includes("check") && !flags.includes("!check");
        }
    }
    if (!enabled) refuse("auto-aur=makepkg-check-disabled");
}
