#!/usr/bin/env node
// Minimal API fixtures from the provider references in jarvis-accounts.md.
// Authored 2026-09-30. fetch is the external stand-in, not Accounts logic.
"use strict";
const { assert, fs, path, tree, environment, world, mutant } = require("./fixtures/jarvis/accounts-world.js");
const http = require("node:http");
const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
const privateKey = "fixture-secret-private";
const chat = { choices: [{ message: { role: "assistant", content: "OK" }, finish_reason: "length" }],
    usage: { prompt_tokens: 12, completion_tokens: 1, total_tokens: 13 } };
// Each key row's model list, in the ids its provider documents, and the member
// its Check asks: none holds the row's fixed engine model, and each holds a
// variant or an older member the Check must pass over.
const LISTS = {
    openai: [["gpt-realtime-2.1-mini", "gpt-5.4-nano-2026-03-17", "gpt-5.4-nano", "gpt-6-luna", "gpt-6-luna-pro", "gpt-5.6-luna"], "gpt-6-luna"],
    anthropic: [["claude-opus-5-6", "claude-haiku-4-5-20251001", "claude-haiku-5-5"], "claude-haiku-5-5"],
    openrouter: [["google/gemini-nano-banana-3", "openai/gpt-5.9-luna", "openai/gpt-5.10-luna", "openai/gpt-5.10-luna:batch"], "openai/gpt-5.10-luna"],
    groq: [["whisper-large-v3", "openai/gpt-oss-safeguard-20b", "openai/gpt-oss-20b"], "openai/gpt-oss-20b"],
    cerebras: [["qwen-3.8-27b", "gpt-oss-120b"], "gpt-oss-120b"],
    mistral: [["voxtral-mini-latest", "mistral-small-2603", "mistral-embed"], "mistral-small-2603"],
    gemini: [["models/gemini-3.8-flash-lite-tts", "models/gemini-3.1-flash-lite", "models/gemini-3.5-flash-lite", "models/gemini-3.6-flash"], "gemini-3.5-flash-lite"]
};
// Past the 64 KiB reply bound, as OpenRouter's list is.
const catalog = provider => ({ object: "list", data: LISTS[provider][0].map(id => ({ id, object: "model", created: 0 })), padding: "x".repeat(65537) });
const messages = { type: "message", role: "assistant", content: [{ type: "text", text: "OK" }], usage: { output_tokens: 1 } };

world(async () => {
    const env = environment();
    const directory = path.join(env.XDG_STATE_HOME, "vgshell/jarvis");
    const { Secrets } = require(path.join(plugin, "backend/Secrets.js"));
    const store = new Secrets(directory, env);
    const originalFetch = global.fetch;
    const { PROVIDERS } = require(path.join(plugin, "AccountProviders.js"));
    let calls = [], lists = [], attempts = 0, payload = chat, httpStatus = 200, listed = catalog("openai"), listStatus = 200;
    const callLog = () => fs.existsSync(path.join(env.XDG_STATE_HOME, "secret-calls"))
        ? fs.readFileSync(path.join(env.XDG_STATE_HOME, "secret-calls"), "utf8").trim().split("\n").filter(Boolean).map(JSON.parse) : [];
    const standin = async (url, options) => {
        attempts++;
        const rows = fs.readdirSync(path.join(directory, "audit")).filter(name => name.endsWith(".jsonl"));
        assert.ok(rows.length > 0, "audit must exist before fetch");
        const audit = rows.flatMap(name => fs.readFileSync(path.join(directory, "audit", name), "utf8").trim().split("\n").map(JSON.parse));
        assert.equal(audit.at(-1).outcome, "pending");
        assert.equal(audit.at(-1).decision, "send");
        const headers = new Headers(options.headers);
        assert.equal(options.redirect, "manual", "the network door owns redirect refusal");
        if (options.method === "GET") {
            assert.equal(options.body, undefined);
            lists.push({ url, headers });
            return new Response(JSON.stringify(listed), { status: listStatus });
        }
        calls.push({ url, method: options.method, body: JSON.parse(options.body), headers });
        return new Response(typeof payload === "string" ? payload : JSON.stringify(payload), { status: httpStatus });
    };
    global.fetch = standin;
    let cases = 0, controls = 0;

    function account(folder, provider = "openai", origin = "https://api.openai.com") {
        store.remember({ provider, account: "verification", origin, attributes: { application: "fixture", provider } });
        const Judge = require(path.join(folder, "backend/Accounts.js")).Accounts;
        const judge = new Judge(directory, env);
        const before = calls.length, lookedUp = callLog().length;
        const selected = judge.discover().find(item => item.source.kind === "keyring" && item.provider === provider
            && item.source.reference.origin === origin);
        assert.ok(selected);
        assert.equal(calls.length, before, "discovery makes no inference request");
        assert.equal(callLog().length, lookedUp, "discovery never reads a key");
        return { judge, id: selected.id };
    }
    async function verified(folder, provider = "openai", origin = "https://api.openai.com", model = "") {
        const { judge, id } = account(folder, provider, origin);
        const before = calls.length, listsBefore = lists.length;
        const usage = () => require(path.join(plugin, "backend/Audit.js")).readUsage({ state: directory }).rows;
        const usageBefore = usage().length;
        assert.deepEqual(await judge.verify(id, "user", undefined, model), { kind: "verified" });
        assert.equal(calls.length, before + 1, "one inference request");
        assert.equal(lists.length, listsBefore + (model === "" ? 1 : 0), "a requested model reads no list");
        assert.equal(judge.accounts.find(item => item.id === id).state.kind, "verified");
        assert.equal(JSON.stringify(judge.status()).includes(privateKey), false);
        assert.equal(usage().length, usageBefore + (provider === "openai" ? 1 : 0));
        if (provider === "openai") assert.deepEqual([usage().at(-1).call, usage().at(-1).tokens.input, usage().at(-1).tokens.output],
            ["verify", 12, 1], "the explicit Verify response is counted too");
        return calls.at(-1);
    }
    try {
        // noStore: the fields each provider documents for keeping the exchange
        // unstored, beyond the chat body itself.
        const chatRows = [
            ["openai", "/v1/chat/completions", "", "max_completion_tokens", { store: false }, "/v1/models"],
            ["openrouter", "/api/v1/chat/completions", "", "max_tokens", { provider: { data_collection: "deny" } }, "/api/v1/models"],
            ["groq", "/openai/v1/chat/completions", "", "max_tokens", {}, "/openai/v1/models"],
            ["cerebras", "/v1/chat/completions", "", "max_completion_tokens", {}, "/v1/models"],
            ["mistral", "/v1/chat/completions", "", "max_tokens", {}, "/v1/models"],
            ["gemini", "/v1beta/openai/chat/completions", "", "max_tokens", {}, "/v1beta/openai/models"],
            ["cerebras", "/v1/chat/completions", "fixture-model", "max_completion_tokens", {}]
        ];
        assert.deepEqual(Object.keys(LISTS).sort(), PROVIDERS.filter(row => row.kind === "key").map(row => row.id).sort(), "every key row has a list here");
        for (const row of PROVIDERS.filter(item => item.kind === "key"))
            assert.equal(LISTS[row.id][0].some(id => id.replace("models/", "") === row.probe.model), false, row.id + " lists no fixed model");
        const chatBodies = async (folder, rows) => {
            for (const [provider, route, model, limit, noStore, listRoute] of rows) {
                payload = chat;
                listed = catalog(provider);
                const request = await verified(folder, provider, "https://fixture.invalid", model);
                assert.equal(request.url, "https://fixture.invalid" + route);
                const { model: sent, messages: asked, stream, [limit]: tokens, ...extra } = request.body;
                assert.equal(sent, model || LISTS[provider][1]);
                if (model === "") {
                    assert.equal(lists.at(-1).url, "https://fixture.invalid" + listRoute);
                    assert.equal(lists.at(-1).headers.get("authorization"), "Bearer " + privateKey);
                }
                assert.deepEqual(asked, [{ role: "user", content: "Reply OK." }]);
                assert.ok(tokens >= 16, "OpenRouter documents 16 as the least some providers take");
                assert.equal(stream, false);
                assert.deepEqual(extra, noStore, provider + " no-store fields");
                assert.equal(request.headers.get("authorization"), "Bearer " + privateKey);
                cases++;
            }
        };
        await chatBodies(plugin, chatRows);
        await mutant("backend/Accounts.js", "verify-no-store", "Object.assign(body, Providers.select(row.id).noStore);",
            "void Providers;", folder => chatBodies(folder, chatRows.slice(0, 2)));
        await mutant("backend/Accounts.js", "verify-fixed-model", "await this.testModel(account, row, signal)", "row.probe.model",
            folder => chatBodies(folder, chatRows.slice(0, 1)));
        controls += 2;
        payload = messages;
        listed = catalog("anthropic");
        const anthropic = await verified(plugin, "anthropic", "https://fixture.invalid");
        assert.equal(anthropic.url, "https://fixture.invalid/v1/messages");
        assert.equal(anthropic.body.model, LISTS.anthropic[1]);
        assert.equal(lists.at(-1).url, "https://fixture.invalid/v1/models?limit=1000");
        assert.equal(lists.at(-1).headers.get("x-api-key"), privateKey);
        assert.equal(lists.at(-1).headers.get("anthropic-version"), "2023-06-01");
        assert.equal(anthropic.headers.get("x-api-key"), privateKey);
        assert.equal(anthropic.headers.get("anthropic-version"), "2023-06-01");
        cases++;
        payload = chat;
        listed = catalog("openai");

        for (const [value, status, reason] of [
            [{ models: ["fixture"] }, 200, "no-inference"],
            [{ choices: [{ message: { role: "assistant", content: "" } }] }, 200, "no-inference"],
            ["not-json", 200, "reply-json"], [{ ...chat, padding: "x".repeat(65537) }, 200, "reply-limit"],
            [chat, 401, "http-401"], [chat, 404, "http-404"], [chat, 302, "network-redirect"]
        ]) {
            payload = value; httpStatus = status;
            const { judge, id } = account(plugin);
            assert.deepEqual(await judge.verify(id, "user"), { kind: "unavailable", reason });
            cases++;
        }
        payload = chat; httpStatus = 200;
        // The list's own failures: no test request follows one.
        for (const [value, status, reason] of [
            [{ data: [{ id: "gpt-realtime-2.1" }] }, 200, "model-unavailable"], [{ models: [] }, 200, "list-shape"],
            [{ data: [], padding: "x".repeat(4 * 1024 * 1024) }, 200, "reply-limit"],
            [catalog("openai"), 401, "http-401"], [catalog("openai"), 403, "list-http-403"], [catalog("openai"), 404, "list-http-404"]
        ]) {
            listed = value; listStatus = status;
            const { judge, id } = account(plugin);
            const before = calls.length;
            assert.deepEqual(await judge.verify(id, "user"), { kind: "unavailable", reason });
            assert.equal(calls.length, before);
            cases++;
        }
        listed = catalog("openai"); listStatus = 200;
        const neededModel = async folder => {
            const { judge } = account(folder);
            const row = PROVIDERS.find(item => item.id === "ollama");
            const local = judge.account(row, "local", { kind: "found" }, { kind: "local", origin: row.origin });
            judge.accounts = [local];
            const count = attempts;
            assert.deepEqual(await judge.verify(local.id, "user"), { kind: "unavailable", reason: "model-required" });
            assert.equal(attempts, count);
        };
        await neededModel(plugin);
        await mutant("backend/Accounts.js", "verify-model-required",
            'if (row.probe.driver !== "llama" && !model) fail("verify=model-required");',
            'if (false) fail("verify=model-required");', neededModel);
        controls++; cases++;
        const { judge, id } = account(plugin);
        const before = calls.length;
        await assert.rejects(() => judge.verify(id, "automatic"), /explicit-user-required/);
        assert.equal(calls.length, before);
        assert.equal((await judge.verify(id, "user", undefined, "bad\nmodel")).reason, "model-invalid");
        assert.equal(calls.length, before);
        cases++;

        const badOrigin = async folder => {
            const pair = account(folder, "openai", "http://localhost:11434");
            const count = attempts, lookedUp = callLog().length;
            assert.deepEqual(await pair.judge.verify(pair.id, "user"),
                { kind: "unavailable", reason: "network-key-origin" });
            assert.equal(callLog().length, lookedUp, "an origin mismatch cannot read a key");
            assert.equal(attempts, count, "an origin mismatch cannot start fetch");
        };
        await badOrigin(plugin);
        await mutant("backend/Accounts.js", "verify-key-origin", "Net.assertKeyTarget(target.url, ref.origin);",
            "void [target.url, ref.origin];", badOrigin);
        controls++; cases++;

        const doorUse = async folder => {
            const net = require(path.join(folder, "backend/net.js"));
            const create = net.create;
            let used = 0;
            const signals = new Set();
            net.create = selected => {
                const door = create(selected);
                return { ...door, request(...args) { used++; signals.add(args[1].signal); return door.request(...args); } };
            };
            try {
                await verified(folder);
                assert.equal(used, 2, "both requests must use the network door");
                assert.equal(signals.size, 1, "both requests share one deadline");
            }
            finally { net.create = create; }
        };
        await doorUse(plugin);
        const requestLine = "response = await start(() => door.request(item, { url: target.url, method, headers, key, signal }, grants));";
        await mutant("backend/Accounts.js", "verify-door-bypass", requestLine,
            'response = await start(() => fetch(target.url, { method, headers: { ...headers, [key.header]: key.prefix + key.value }, body: method === "GET" ? undefined : item.content, redirect: "manual", signal }).then(response => ({ kind: "response", response, close() {} })));',
            doorUse);
        controls++;

        const unavailableAudit = async folder => {
            const pair = account(folder);
            const saved = path.join(directory, "audit-saved");
            fs.renameSync(path.join(directory, "audit"), saved);
            fs.writeFileSync(path.join(directory, "audit"), "not-a-directory");
            const count = attempts;
            try {
                assert.equal((await pair.judge.verify(pair.id, "user")).reason, "audit-unavailable");
                assert.equal(attempts, count, "audit refusal prevents a request");
            } finally {
                fs.unlinkSync(path.join(directory, "audit"));
                fs.renameSync(saved, path.join(directory, "audit"));
            }
        };
        await unavailableAudit(plugin);
        const auditNeedle = "const started = audit.before(event, send);";
        await mutant("backend/Accounts.js", "verify-audit-bypass", auditNeedle,
            "const started = { kind: \"started\", value: send() };",
            unavailableAudit);
        controls++; cases++;

        await mutant("backend/Accounts.js", "verify-release-grant", 'const grants = [{ recipients: selected, labels: ["command"] }];',
            "const grants = [];", folder => verified(folder));
        controls++;
        await mutant("backend/Accounts.js", "verify-inference-proof",
            'fail("verify=no-inference");\n            const saved',
            'void 0;\n            const saved', async folder => {
                payload = { choices: [{ message: { role: "assistant", content: "" } }] };
                try {
                    const pair = account(folder);
                    assert.equal((await pair.judge.verify(pair.id, "user")).reason, "no-inference");
                } finally { payload = chat; }
            });
        controls++;
        const replyLimit = async folder => {
            payload = { ...chat, padding: "x".repeat(65537) };
            try {
                const pair = account(folder);
                assert.equal((await pair.judge.verify(pair.id, "user")).reason, "reply-limit");
            } finally { payload = chat; }
        };
        await replyLimit(plugin);
        await mutant("backend/Accounts.js", "verify-reply-bound", "if (size > bound)",
            "if (false)", replyLimit);
        controls++;
        const clearedKey = async folder => {
            const pair = account(folder);
            const lookup = pair.judge.secrets.lookup.bind(pair.judge.secrets);
            const read = [];
            pair.judge.secrets.lookup = ref => { read.push(lookup(ref)); return read.at(-1); };
            assert.deepEqual(await pair.judge.verify(pair.id, "user"), { kind: "verified" });
            assert.equal(read.length, 2);
            assert.ok(read.every(bytes => bytes.every(value => value === 0)), "each retrieved key Buffer is cleared");
        };
        await clearedKey(plugin);
        await mutant("backend/Accounts.js", "verify-clear-key", "keyBytes?.fill(0);",
            "void keyBytes;", clearedKey);
        controls++;

        const noDiscoveryRequest = async folder => {
            const before = attempts;
            account(folder);
            await new Promise(resolve => setImmediate(resolve)); // Complete any mistakenly started async request.
            assert.equal(attempts, before);
        };
        await noDiscoveryRequest(plugin);
        await mutant("backend/Accounts.js", "verify-during-discovery", "this.accounts = result.slice(0, MAX_ROWS);\n        return this.accounts;",
            'this.accounts = result.slice(0, MAX_ROWS);\n        void this.verify(result.find(item => item.source.kind === "keyring").id, "user");\n        return this.accounts;',
            noDiscoveryRequest);
        controls++;

        global.fetch = undefined;
        await assert.rejects(() => verified(plugin), assert.AssertionError,
            "removing the fetch stand-in breaks verification without host fallback");
        global.fetch = standin;
        cases++;
        // Real loopback HTTP uses the real network door. These listeners live
        // only in J09's private namespace and never expose a host model.
        const servers = [];
        const localCalls = [];
        try {
            for (const [port, expectedPath, reply] of [
                [11434, "/api/generate", { done: true, response: "OK", eval_count: 1 }],
                [8080, "/completion", { content: "OK", tokens_predicted: 1 }],
                [1234, "/v1/chat/completions", chat]
            ]) {
                const server = http.createServer((req, res) => {
                    let text = "";
                    req.on("data", chunk => { text += chunk; });
                    req.on("end", () => {
                        localCalls.push({ port, url: req.url, body: JSON.parse(text), headers: req.headers });
                        assert.equal(req.url, expectedPath);
                        res.writeHead(200, { "content-type": "application/json" });
                        res.end(JSON.stringify(reply));
                    });
                });
                servers.push(server);
                await new Promise((resolve, reject) => {
                    server.once("error", reject);
                    server.listen(port, "127.0.0.1", resolve);
                });
            }
            global.fetch = originalFetch;
            for (const [provider, model, tokens] of [
                ["ollama", "fixture-model", "num_predict"], ["llama-server", "", "n_predict"], ["lm-studio", "fixture-model", "max_tokens"]
            ]) {
                const Judge = require(path.join(plugin, "backend/Accounts.js")).Accounts;
                const judge = new Judge(directory, env);
                const selected = judge.discover().find(item => item.source.kind === "local" && item.provider === provider);
                const before = localCalls.length;
                assert.deepEqual(await judge.verify(selected.id, "user", undefined, model), { kind: "verified" });
                assert.equal(localCalls.length, before + 1);
                const request = localCalls.at(-1);
                assert.equal(request.body.options?.[tokens] ?? request.body[tokens], 1);
                assert.equal(request.headers.authorization, undefined);
                cases++;
            }
        } finally {
            global.fetch = standin;
            for (const server of servers) {
                server.closeAllConnections();
                await new Promise(resolve => server.close(resolve));
            }
        }
        const verifiedAudit = fs.readdirSync(path.join(directory, "audit")).filter(name => name.endsWith(".jsonl"))
            .map(name => fs.readFileSync(path.join(directory, "audit", name), "utf8")).join("");
        assert.equal(verifiedAudit.includes(privateKey), false);
        for (const call of callLog()) {
            assert.equal(call.args[0], "lookup");
            assert.equal(JSON.stringify(call).includes(privateKey), false);
            assert.equal(call.env.OPENAI_API_KEY, undefined);
        }
        console.log("test-jarvis-account-verify: ok cases=" + cases + " controls=" + controls);
    } finally { global.fetch = originalFetch; }
});
