"use strict";
// The screenshot scene's private Node command calls this with the helper
// already identified as its bundled copy or a snapshot of that copy.
const fs = require("node:fs");
const path = require("node:path");

async function main(args) {
    const [portFile, expectedTree, home, helper, flag, tree, gateway] = args;
    if ((args.length !== 6 && args.length !== 7) || flag !== "--tree" ||
        !path.isAbsolute(tree) || path.resolve(tree) !== expectedTree ||
        process.env.HOME !== home || (gateway !== undefined && gateway !== "--gateway")) {
        process.stderr.write("ai-usage: fixture=arguments\n");
        process.exitCode = 2;
        return;
    }

    const port = fs.readFileSync(portFile, "utf8").trim();
    if (!/^[1-9][0-9]{0,4}$/.test(port) || Number(port) > 65535) {
        process.stderr.write("ai-usage: fixture=port\n");
        process.exitCode = 2;
        return;
    }
    const origin = "http://127.0.0.1:" + port;
    // loads: shell/plugins/vgs.ai-usage/backend/usage.js -- the scene supplies the bundled helper or its private scanner snapshot
    const { read } = require(helper);
    const result = await read(expectedTree, process.env, {
        origin,
        copilotOrigin: origin,
        gatewayOrigin: origin,
        secretTool: path.join(__dirname, "secret-tool"),
        gateway: gateway === "--gateway"
    });
    process.stdout.write(JSON.stringify(result) + "\n");
}

main(process.argv.slice(2)).catch(() => {
    process.stderr.write("ai-usage: fixture=read-failed\n");
    process.exitCode = 1;
});
