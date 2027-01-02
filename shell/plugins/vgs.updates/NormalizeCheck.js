#!/usr/bin/env node
"use strict";
const { spawn } = require("node:child_process");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { createInterface } = require("node:readline");

const [vgshell, target] = process.argv.slice(2);
const lib = path.join(path.dirname(vgshell), "lib");
const { load } = require(path.join(lib, "qml-library.js"));
const { lockFile, main, refuse, replaceFile, writing } = require(path.join(lib, "judge-files.js"));
const PageReference = load(path.join(lib, "..", "..", "shell", "Commons", "PageReference.js"));
const Logic = load(path.join(__dirname, "UpdatesLogic.js"), { "qs.Commons 1.0": { PageReference } });

const otherSources = ["vgs", "plugins", "themes"];

async function check(statusFile) {
  const retrying = target !== "";
  let previous = null;
  if (retrying) {
    let text;
    try {
      text = fs.readFileSync(statusFile, "utf8");
    } catch (e) {
      refuse("snapshot=unreadable error=" + e.code);
    }
    const judged = Logic.parseSnapshotText(text);
    if (!judged.ok) refuse("snapshot=" + judged.error);
    if (!Logic.retryableSource(judged.snapshot.sources, target))
      refuse("retry=unavailable source=" + target);
    previous = judged.snapshot;
  }

  const live = new Set();
  let stopped = false;
  function stop(exitCode) {
    if (stopped) return;
    stopped = true;
    process.exitCode = exitCode;
    for (const child of live) child.kill("SIGTERM");
  }
  for (const signal of ["TERM", "INT", "HUP"])
    process.on("SIG" + signal, () => stop(128 + os.constants.signals["SIG" + signal]));
  process.stdout.on("error", error => {
    process.stderr.write("updates-check: refused: stdout=unwritable error=" + error.code + "\n");
    stop(1);
  });

  function probe(args, onLine, input) {
    const child = spawn("env", ["--default-signal=TERM,INT,HUP", "setpriv", "--pdeathsig", "TERM", "--",
      path.join(lib, "owned-group.py"), String(process.pid), "5", vgshell, ...args], {
      detached: true,
      stdio: [input === undefined ? "ignore" : "pipe", "pipe", "pipe"]
    });
    if (child.pid !== undefined) live.add(child);
    // The exit event follows reaping. Exclude the child from later signal
    // delivery even if a buffered stdout line still waits for close.
    child.once("exit", () => live.delete(child));
    return new Promise(resolve => {
      let stdout = "";
      let stderr = "";
      let failure = "";
      child.once("error", error => { failure = "spawn=" + error.code; });
      child.stderr.setEncoding("utf8");
      child.stderr.on("data", text => { stderr += text; });
      if (onLine === undefined) {
        child.stdout.setEncoding("utf8");
        child.stdout.on("data", text => { stdout += text; });
      } else {
        const lines = createInterface({ input: child.stdout, crlfDelay: Infinity });
        lines.on("line", onLine);
        lines.on("error", error => { failure = "stdout=" + error.code; });
      }
      if (input !== undefined) {
        // A refusal before self reads its input is reported by its exit.
        child.stdin.on("error", error => { if (error.code !== "EPIPE") failure = "stdin=" + error.code; });
        child.stdin.end(input);
      }
      // Streams finish by close even if the owner exited first.
      // https://nodejs.org/api/child_process.html#event-close
      child.once("close", (code, signal) => {
        live.delete(child);
        resolve({ status: failure === "" ? (code ?? 128 + os.constants.signals[signal]) : null,
          stdout, stderr: failure || stderr });
      });
    });
  }

  let packageIds = null;
  let streamError = "";
  let self;
  let aurRetry;
  const rows = new Map();
  const emit = event => {
    if (!stopped) process.stdout.write(JSON.stringify(event) + "\n");
  };
  function complete(source, row, aur) {
    rows.set(source, row);
    if (packageIds !== null) emit({ kind: "source", source, row, aur });
  }
  function start(ids) {
    packageIds = ids;
    emit({ kind: "start", sources: retrying ? ids : ids.concat(otherSources) });
    for (const [source, row] of rows) emit({ kind: "source", source, row });
  }
  function selfStatus(aurResult) {
    return probe(["self", "status", "--json", "--aur-result"], undefined, JSON.stringify(aurResult));
  }
  function startSelf(aurResult) {
    self = selfStatus(aurResult).then(result => {
      const aur = rows.get("aur");
      const corrected = aur == null ? null : { ...aur };
      const row = Logic.normalizeSelf(result, Date.now(), corrected === null ? [] : [corrected]);
      const changed = corrected !== null && corrected.count !== aur.count;
      if (changed) rows.set("aur", corrected);
      complete("vgs", row, changed ? corrected : undefined);
    });
  }

  function packageLine(line) {
    if (stopped || streamError !== "") return;
    let event;
    try {
      event = JSON.parse(line);
    } catch (e) {
      streamError = "unparseable pkg line";
      return;
    }
    if (packageIds === null && event?.kind === "start" && Array.isArray(event.sources)
        && event.sources.every(id => typeof id === "string" && /^[a-z][a-z0-9-]*$/.test(id)
          && id !== "packages" && !otherSources.includes(id))
        && new Set(event.sources).size === event.sources.length
        && (!retrying || (event.sources.length === 1 && event.sources[0] === target))) {
      start(event.sources);
      if (!retrying && !packageIds.includes("aur")) startSelf(null);
      return;
    }
    if (packageIds === null || event?.kind !== "source" || !packageIds.includes(event.source)
        || aurRetry !== undefined || rows.has(event.source) || (event.row !== null && event.row?.source !== event.source)) {
      streamError = "unexpected pkg event";
      return;
    }
    let row = null;
    if (event.row !== null) {
      const judged = Logic.snapshotRow(event.row);
      if (judged.row === undefined) {
        streamError = "unparseable pkg row";
        return;
      }
      row = judged.row;
    }
    if (retrying && event.source === "aur" && row?.count != null && row.error === null) {
      // The AUR query names the package without the new commit. Reuse the
      // installed-files decision for this AUR row, even if the cached VGS
      // result answered for a different commit.
      aurRetry = selfStatus(event.row).then(result => {
        const cached = previous.sources.find(source => source.source === "vgs");
        const pair = Logic.retryAur(result, row, cached);
        if (!pair.vgs) return complete("aur", pair.aur);
        rows.set("vgs", pair.vgs);
        rows.set("aur", pair.aur);
        emit({ kind: "source", source: "aur", row: pair.aur, vgs: pair.vgs });
      });
      return;
    }
    complete(event.source, row);
    if (!retrying && event.source === "aur") startSelf(event.row);
  }

  const outdated = {};
  const details = retrying ? [] : [["plugins", "plugin"], ["themes", "theme"]].map(([source, verb]) =>
    probe([verb, "outdated", "--json"]).then(result => {
      outdated[source] = result;
      complete(source, Logic.normalizeOutdated(source, result, Date.now()));
    }));
  const pkgArgs = ["pkg", "check", "--stream"];
  if (retrying) pkgArgs.push("--source", target);
  const pkg = await probe(pkgArgs, packageLine);
  await aurRetry;
  const incomplete = packageIds === null || packageIds.some(id => !rows.has(id));
  const pkgError = pkg.status !== 0 ? Logic.commandError("pkg", pkg)
    : streamError || (incomplete ? "incomplete pkg stream" : "");
  if (!stopped) {
    if (packageIds === null) start([retrying ? target : "packages"]);
    for (const id of packageIds) {
      if (!rows.has(id)) complete(id, Logic.sourceRow(id, null, [], null, pkgError));
    }
    if (!retrying && self === undefined) startSelf({ source: "aur", error: pkgError });
  }
  await Promise.all(details.concat(self ?? []));
  if (stopped) return;
  // A failed package stream can have useful partial readings, but does
  // not supersede the committed cache or advance its freshness.
  if (pkgError !== "") refuse("pkg=" + pkgError);

  const sources = retrying
    ? previous.sources.map(row => rows.has(row.source) ? rows.get(row.source) : row).filter(row => row !== null)
    : packageIds.concat(otherSources).map(id => rows.get(id)).filter(row => row !== null);
  // A whole check that reached no server found nothing out: it leaves the
  // committed cache and its freshness as a failed package stream does.
  if (!retrying && Logic.unreachedCheck(sources, outdated)) refuse(Logic.UNREACHED_CHECK);
  const snapshot = { checkedAt: retrying ? previous.checkedAt : Date.now(), sources, error: null };
  replaceFile(statusFile, JSON.stringify(snapshot) + "\n", "snapshot");
  emit({ kind: "snapshot", snapshot });
}

main(async () => {
  const stateHome = process.env.XDG_STATE_HOME || path.join(os.homedir(), ".local", "state");
  const runtimeDir = process.env.XDG_RUNTIME_DIR || stateHome;
  const file = path.join(runtimeDir, "vgshell/updates-check.lock");
  const lock = lockFile(file, true);
  if (lock.state !== "held") refuse("lock=failed error=" + lock.error);
  const stateDir = path.join(stateHome, "vgshell/updates");
  try {
    // outcome.json owns the rebuild report. No reader uses this old file.
    const oldRecord = path.join(stateDir, "rebuild-failed.json");
    writing(oldRecord, "rebuild-record", () => fs.rmSync(oldRecord, { force: true }));
    await check(path.join(stateDir, "status.json"));
  } finally {
    lock.release();
  }
}, "updates-check");
