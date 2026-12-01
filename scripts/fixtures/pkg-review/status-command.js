"use strict";
const path = require("node:path");

// Provider status contracts with no real login data. Worlds which do not
// opt in have no status answer and exercise review-launch handling.
function handleStatus(name, args) {
    const verb = name === "claude" ? "auth" : name === "codex" ? "login" : null;
    if (verb === null || args.length !== 2 || args[0] !== verb || args[1] !== "status") return false;
    const folder = name === "claude" ? process.env.CLAUDE_CONFIG_DIR : process.env.CODEX_HOME;
    const key = name + "/" + (folder ? path.basename(folder) : "default");
    const signedIn = JSON.parse(process.env.REVIEW_STATUS || "{}")[key];
    if (typeof signedIn !== "boolean") {
        process.exitCode = 2;
        return true;
    }
    if (name === "claude") console.log(JSON.stringify({ loggedIn: signedIn }));
    else console.error(signedIn ? "Logged in using ChatGPT" : "Not logged in");
    process.exitCode = signedIn ? 0 : 1;
    return true;
}

module.exports = { handleStatus };
