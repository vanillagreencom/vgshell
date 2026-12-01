"use strict";
const fs = require("node:fs"), path = require("node:path");

function accountFolder(name) {
    return (name === "claude" ? process.env.CLAUDE_CONFIG_DIR : process.env.CODEX_HOME) || null;
}

// Provider status contracts with no real login data. Worlds which do not
// opt in have no status answer and exercise review-launch handling.
function handleStatus(name, args) {
    const verb = name === "claude" ? "auth" : name === "codex" ? "login" : null;
    if (verb === null || args.length !== 2 || args[0] !== verb || args[1] !== "status") return false;
    const folder = accountFolder(name);
    if (process.env.REVIEW_WORLD) fs.appendFileSync(path.join(process.env.REVIEW_WORLD, "calls.jsonl"),
        JSON.stringify({ kind: "account-status", name, folder }) + "\n");
    const key = name + "/" + (folder ? path.basename(folder) : "default");
    const signedIn = JSON.parse(process.env.REVIEW_STATUS || "{}")[key];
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

module.exports = { accountFolder, handleStatus };
