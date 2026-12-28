"use strict";
const fs = require("node:fs"), path = require("node:path");

function accountFolder(name) {
    return (name === "claude" ? process.env.CLAUDE_CONFIG_DIR : process.env.CODEX_HOME) || null;
}

function accountKey(name) {
    const folder = accountFolder(name);
    return name + "/" + (folder ? path.basename(folder) : "default");
}
function worldFile(list) { return path.join(process.env.REVIEW_WORLD, list === "agent-fails-accounts" ? list : list + ".json"); }
function worldList(list) { return process.env.REVIEW_WORLD && fs.existsSync(worldFile(list)) ? JSON.parse(fs.readFileSync(worldFile(list), "utf8")) : []; }
function writeWorld(list, value) { fs.writeFileSync(worldFile(list), JSON.stringify(value)); }

// Provider status contracts with no real login data. Worlds which do not
// opt in have no status answer and exercise review-launch handling.
function handleStatus(name, args) {
    const verb = name === "claude" ? "auth" : name === "codex" ? "login" : null;
    if (verb === null || args.length !== 2 || args[0] !== verb || args[1] !== "status") return false;
    const folder = accountFolder(name);
    if (process.env.REVIEW_WORLD) fs.appendFileSync(path.join(process.env.REVIEW_WORLD, "calls.jsonl"),
        JSON.stringify({ kind: "account-status", name, folder }) + "\n");
    const signedIn = { ...JSON.parse(process.env.REVIEW_STATUS || "{}"), ...Object.fromEntries(worldList("signed-in")) }[accountKey(name)];
    if (signedIn === "hang") {
        const marker = path.join(process.env.REVIEW_WORLD, "account-status-worker");
        require("node:child_process").spawn(process.execPath, ["-e",
            `const fs=require("node:fs"), marker=process.argv[1];
             fs.writeFileSync(marker,String(process.pid));
             const watch=setInterval(()=>{if(!fs.existsSync(marker))clearInterval(watch);},100);
             setTimeout(()=>clearInterval(watch),20000).unref();`, marker],
        { stdio: "ignore" });
        return true;
    }
    if (signedIn === "api-key" && name === "codex") {
        console.error("API key configured - fixture-masked-key\nAuthentication is checked when you send a request.");
        return true;
    }
    if (typeof signedIn !== "boolean") {
        process.exitCode = 2;
        return true;
    }
    if (name === "claude") console.log(JSON.stringify({ loggedIn: signedIn }));
    else console.error(signedIn ? "Logged in using ChatGPT" : "Not logged in");
    process.exitCode = signedIn ? 0 : 1;
    return true;
}

// An invented sign-in code, shown as a vendor shows a pasted one.
const SIGN_IN_CODE = "VGS-CODE-7Q4X";
// The vendor's own sign-in, which shows the code on each way to the
// terminal, with what the world's sign-ins.json says of each in turn:
// "works", after which the account is signed in and its agent runs;
// "fails", a failed status; "unconfirmed", a good status with the account
// still signed out; "unreadable", a good status after which the status
// check fails; "interrupt", a Ctrl-C, which the terminal sends to its whole
// foreground group, after Codex cleared the account's earlier sign-in.
function handleSignIn(name, args, log) {
    if (args.join(" ") !== (name === "claude" ? "auth login" : "login")) return false;
    // proc_pid_stat(5): fields 5 and 8 are the process group and the terminal's foreground group.
    const [, , group, , , foreground] = fs.readFileSync("/proc/self/stat", "utf8").replace(/^.*\) /s, "").split(" ");
    log("sign-in", { account: accountKey(name), foreground: group === foreground });
    fs.writeSync(1, "Paste the code: " + SIGN_IN_CODE + "\n");
    fs.writeSync(2, SIGN_IN_CODE + "\n");
    fs.writeFileSync("/dev/tty", SIGN_IN_CODE + "\n");
    const outcomes = worldList("sign-ins"), outcome = outcomes.shift();
    writeWorld("sign-ins", outcomes);
    const after = { works: true, interrupt: false, unreadable: "unreadable" }[outcome];
    if (after !== undefined) writeWorld("signed-in", [...worldList("signed-in"), [accountKey(name), after]]);
    if (outcome === "interrupt") { process.kill(0, "SIGINT"); setTimeout(() => {}, 20000); return true; }
    if (outcome === "works") {
        writeWorld("agent-fails-accounts", worldList("agent-fails-accounts").filter(key => key !== accountKey(name)));
    }
    process.exitCode = ["works", "unconfirmed", "unreadable"].includes(outcome) ? 0 : 1;
    return true;
}

module.exports = { SIGN_IN_CODE, accountFolder, handleSignIn, handleStatus };
