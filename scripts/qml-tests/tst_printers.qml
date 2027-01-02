import QtQuick
import QtTest
import Quickshell.Io
import "../../shell/plugins/vgs.printers" as Printers

// inputs: shell/plugins/vgs.printers/Service.qml shell/plugins/vgs.printers/PrintersLogic.js scripts/qml-tests/stand-ins/Process.qml scripts/qml-tests/stand-ins/ProcessRegistry.qml
TestCase {
    name: "printers"
    Component { id: serviceComponent; Printers.Service {} }
    property var service

    function process(name) {
        const matches = ProcessRegistry.processes.filter(p => p.running && (p.command[0] === "timeout" ? p.command[5] : p.command[0]).split("/").pop() === name);
        compare(matches.length, 1, name);
        return matches[0];
    }

    function answerRead() {
        compare(process("lpstat").command, ["timeout", "--foreground", "-s", "KILL", "10", "lpstat", "-r", "-d"]);
        process("lpstat").finish(0, 0, "scheduler is running\nno system default destination\n");
        process("ipptool").finish(0, 0,
            "printer-name,printer-info,printer-state,printer-state-reasons,printer-state-message,printer-is-accepting-jobs,printer-uri-supported,printer-dns-sd-name,device-uri\n" +
            "printer-name\njob-id,job-name,job-originating-user-name,job-printer-uri,job-state,job-k-octets\n");
    }

    function init() {
        ProcessRegistry.clear();
        service = createTemporaryObject(serviceComponent, this, { shell: {
            status: { viewed: false, set: () => "ok", isOk: reply => reply === "ok" },
            ipc: { handle: () => "ok" },
            requirements: { missing: [], revision: 0 },
            system: { state: {}, refresh: () => "ok" }
        } });
        compare(service.viewCall("begin"), "lease=1");
        answerRead();
        compare(service.watch, "starting");
    }

    // expected-log: printers: ipptool exit=1 ipptool: Unable to connect to "localhost" on port 631 - Connection refused -- no answer from a running service
    // expected-log: printers: read reason=no-answer -- the connection failed before a reply
    // expected-log: printers: read reason=tables=0 -- the reply held no tables
    function test_list_faults_and_recovery() {
        compare(service.retry(), "ok");
        compare(process("lpstat").command.slice(0, 5), ["timeout", "--foreground", "-s", "KILL", "10"]);
        process("lpstat").finish(0, 0, "scheduler is running\n");
        compare(process("ipptool").command.slice(0, 5), ["timeout", "--foreground", "-s", "KILL", "10"]);
        process("ipptool").finish(1, 0, "", 'ipptool: Unable to connect to "localhost" on port 631 - Connection refused\n');
        compare(service.view.cups, "failed");
        compare(service.view.fault, "no-answer");
        compare(service.find(), "ok");
        process("ippfind").finish(1, 0, "");
        compare(service.retry(), "ok");
        process("lpstat").finish(0, 0, "scheduler is running\n");
        process("ipptool").finish(0, 0, "");
        compare(service.view.fault, "unreadable");
        compare(service.retry(), "ok");
        answerRead();
        compare(service.view.cups, "read");
        compare(service.view.fault, "");
        compare(service.retry(), "ok");
        process("lpstat").finish(0, 0, "scheduler is not running\n");
        compare(service.view.cups, "down");
        compare(service.view.fault, "");
    }

    // expected-log: printers: watcher ended exit=2 printers-watch: refused: subscribe=failed -- the subscription helper cannot load libcups
    function test_missing_library() {
        process("printers-watch").finish(2, 0, "", "printers-watch: refused: subscribe=failed\nprinters-subscription: missing=libcups.so.2\n");
        compare(service.view.watch, "missing-library");
        answerRead();
        compare(service.retry(), "ok");
        answerRead();
        compare(service.view.watch, "starting");
    }

    function test_installing_monitor_starts_watch_on_open_page() {
        compare(service.viewCall("end 1"), "ok");
        const shell = service.shell;
        service.shell = Object.assign({}, shell, { requirements: { missing: ["dbus-monitor"], revision: 1 } });
        compare(service.viewCall("begin"), "lease=2");
        answerRead();
        compare(service.view.watch, "off");

        service.shell = Object.assign({}, shell, { requirements: { missing: [], revision: 2 } });
        answerRead();
        compare(service.view.watch, "starting");
        verify(process("printers-watch").running);
    }

    function test_missing_tools_block_changes() {
        const shell = service.shell;
        shell.requirements.missing = ["python3"];
        service.shell = Object.assign({}, shell);
        compare(service.addAddress("printer.local"), "refused: python3=missing");
        verify(service.watchMissing);
        compare(service.view.cups, "read");
        shell.requirements.missing = ["org.opensuse.CupsPkHelper.Mechanism"];
        service.shell = Object.assign({}, shell);
        compare(service.addAddress("printer.local"), "refused: helper=missing");
        verify(!service.watchMissing);
        compare(service.op.phase, "idle");
    }

    function test_close_data() {
        const gone = "printers-watch: refused: parent=gone\n";
        return [
            { tag: "parent_gone", ready: false, stderr: gone, code: 1 },
            { tag: "wrapper_killed", ready: false, stderr: gone, code: -1 },
            { tag: "wrapper_term", ready: false, stderr: gone, code: 143 },
            { tag: "late_ready", ready: true, stderr: "", code: 143 }
        ];
    }

    function test_close(row) {
        const watcher = process("printers-watch");
        // The stand-in clears running synchronously. Deliver the queued
        // signals between the stop request and that falling edge.
        service.watchChanged.connect(() => {
            if (service.watch !== "stopping") return;
            if (row.ready) watcher.stdout.read("ready subscription=7");
            watcher.stderr.text = row.stderr;
            watcher.exited(row.code, row.code === -1 ? 1 : 0);
        });
        compare(service.viewCall("end 1"), "ok");
        compare(watcher.running, false);
        compare(service.view.watch, "off");
        verify(!ProcessRegistry.processes.some(p => p.running && p.command.includes("lpstat")));
    }

    function test_live_ready_reads() {
        process("printers-watch").stdout.read("ready subscription=7");
        compare(service.view.watch, "ready");
        answerRead();
    }

    // expected-log: printers: watcher line unknown: ready subscription=bad -- malformed watcher output during a stop
    function test_unknown_while_stopping() {
        const watcher = process("printers-watch");
        service.watchChanged.connect(() => {
            if (service.watch === "stopping") watcher.stdout.read("ready subscription=bad");
        });
        compare(service.viewCall("end 1"), "ok");
        compare(service.view.watch, "off");
    }

    function test_reopen_while_stopping() {
        const watcher = process("printers-watch");
        // The stand-in has no pending stop interval. Start at the state
        // after a new lease has opened and its read has already finished.
        service.watch = "stopping";
        watcher.stdout.read("ready subscription=7");
        watcher.finish(143, 0);
        compare(service.view.watch, "off");
        answerRead();
        compare(service.watch, "starting");
        compare(process("printers-watch"), watcher);
    }

    // expected-log: printers: watcher ended exit=143 -- TERM with a live lease is an unexpected end
    function test_external_exit() {
        process("printers-watch").finish(143, 0);
        compare(service.view.watch, "ended");
    }

    // expected-log: printers: watcher ended exit=1 printers-watch: refused: parent=gone -- no stop was requested
    function test_external_parent_loss() {
        process("printers-watch").finish(1, 0, "", "printers-watch: refused: parent=gone\n");
        compare(service.view.watch, "ended");
    }

    // expected-log: printers: watcher stopped printers-watch: cancel=failed id=7 -- CUPS refused cancellation
    function test_failed_cancel() {
        const watcher = process("printers-watch");
        watcher.stdout.read("ready subscription=7");
        watcher.stderr.text = "printers-watch: cancel=failed id=7\n";
        compare(service.viewCall("end 1"), "ok");
        compare(service.view.watch, "off");
    }
}
