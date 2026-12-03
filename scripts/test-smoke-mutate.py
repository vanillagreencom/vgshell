#!/usr/bin/env python3
# loads: scripts/smoke/mutate.py scripts/smoke/startup-controls.py scripts/smoke/mutation_core.py scripts/qml_controls.py scripts/qml_source.py scripts/shell_source.py bin/vgshell-scan -- the test invokes the mutation CLIs and their shared readers
# loads: scripts/fixtures/jarvis/scripted.js -- the instrumentation proof reads the adjacent module's original bytes
"""Exercise the production mutation CLI without running the smoke world."""

import json
import os
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


SCRIPTS = Path(__file__).resolve().parent
MUTATOR = SCRIPTS / "smoke/mutate.py"
STARTUP = SCRIPTS / "smoke/startup-controls.py"
MUTATION_CORE = SCRIPTS / "smoke/mutation_core.py"
NAME = "picked-screen-portal"
RELATIVE = "shell/plugins/vgs.capture/ShareSession.qml"
STOCK = b"""import QtQuick
Item {
    function choose(answer) {
        const handed = answer.screen && handOff(answer.id);
        return handed;
    }
}
"""
SCRIPTED_DAEMON = """if (argumentsInvalid) { refuse(); }
else {
    function snapshot() {
        observe(() => runner.dispatch({ type: "snapshot", engine: engine.engine() }));
        runner.dispatch({ engine: engine /* method */ .engine(), locked: context.locked, type: "snapshot", });
    }
    function read(chunk) {
        try {
            for (const line of framed /* input */ .lines) {
                const message = Protocol /* wire */ .accept(line, 'shell');
                if (first) { recover(); }
                if (first) {
                    watch(() => { audio.playbackSource = engine.playbackSource; });
                    const auditFailures = (rows) => {
                        if (!ending) write({ revision: context.revision, rows, type: 'audit-failures' });
                    };
                    tasks = TaskRunner /* factory */ .create({
                        neighbor: rows => { write({ type: "task-list", rows }); },
                        changed: views => {
                            const rows = Tasks.rows(views);
                            write(status);
                            if (!ending) { write({ rows, type: "task-list", revision: context.revision }); }
                        }
                    });
                    audio /* playback */ .playbackSource = engine.playbackSource;
                }
            }
        } catch (error) { fault(error); }
    }
}
"""
SCRIPTED_ENGINE = """const DRIVERS = Object.freeze({ "openai-chat": OpenAIChat });
function create(options) {
    function judge(settings) {
        plan = select(settings);
        plan = held.plan;
    }
}
"""


class Mutation(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.world = Path(scratch.name).resolve() / "world"
        self.sandbox = self.world / "tmp/vgshell-smoke.test"
        self.stock = self.sandbox / "repo" / RELATIVE
        self.target = self.sandbox / f"tree-{NAME}" / RELATIVE
        for path in (self.stock, self.target):
            path.parent.mkdir(parents=True)
            path.write_bytes(STOCK)

    def invoke(self, *, name=NAME, sandbox=None, world=None):
        return subprocess.run(
            [sys.executable, "-B", str(MUTATOR), name, str(sandbox or self.sandbox)],
            env={"VGSHELL_WORLD_ROOT": str(world or self.world)},
            capture_output=True, text=True, timeout=10,
        )

    def refused(self, **kwargs):
        reply = self.invoke(**kwargs)
        self.assertEqual(reply.returncode, 2, reply.stderr)
        self.assertIn("smoke-mutation: refused", reply.stderr)
        self.assertEqual(self.stock.read_bytes(), STOCK)
        return reply.stderr

    def scripted(self, env, *args):
        return subprocess.run(
            [sys.executable, "-I", "-B", str(MUTATOR), *map(str, args)], env=env,
            capture_output=True, text=True, timeout=10,
        )

    def test_startup_only_edits_a_named_startup_copy(self):
        name = "harness-layer-no-left"
        relative = "shell/Hosts/OverlaySurface.qml"
        source = """PanelWindow {
    id: surface
    Instantiator {
        id: inputRegions
        model: surface.inputItems
    }
}
"""
        target = self.sandbox / f"tree-{name}" / relative
        target.parent.mkdir(parents=True)
        target.write_text(source)
        unrelated = self.sandbox / "repo" / relative
        unrelated.parent.mkdir(parents=True)
        unrelated.write_text(source)
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        reply = self.scripted(env, name, self.sandbox)
        self.assertEqual(reply.returncode, 2, reply.stderr)
        self.assertEqual(target.read_text(), source)
        for selected, status in ((NAME, 2), (name, 0)):
            with self.subTest(selected=selected):
                reply = subprocess.run(
                    [sys.executable, "-I", "-B", str(STARTUP), selected, str(self.sandbox)],
                    env=env, capture_output=True, text=True, timeout=10,
                )
                self.assertEqual(reply.returncode, status, reply.stderr)
        self.assertEqual(target.read_text(), source.replace("surface.inputItems", "surface.inputItems.slice(1)"))
        self.assertEqual(unrelated.read_text(), source)
        self.assertEqual(self.target.read_bytes(), STOCK)

    def test_network_control_uses_only_the_worlds_private_override(self):
        relative = "NetworkBody.qml"
        override = self.sandbox / "home/.config/vgshell/plugins/vgs.network"
        stock = self.sandbox / "repo/shell/plugins/vgs.network"
        source = """FocusScope {
    function decoy() { const key = unrelated; }
    function chooseDns(provider) {
        const key = provider /* choice */ === "default" ? "dnsDefault" : "dns" + provider;
        apply(key);
    }
}
"""
        stock.mkdir(parents=True)
        (stock / relative).write_text(source)
        override.parent.mkdir(parents=True)
        override.symlink_to(stock, target_is_directory=True)
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--network-control", "dns-action", self.sandbox)
        refused = self.scripted(env, *args)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertEqual((stock / relative).read_text(), source)
        override.unlink()
        override.mkdir()
        (override / relative).write_text(source)
        prepared = self.scripted(env, *args)
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        expected = source.replace('provider /* choice */ === "default" ? "dnsDefault" : "dns" + provider', '"dnscustom"')
        self.assertEqual((override / relative).read_text(), expected)
        self.assertEqual((stock / relative).read_text(), source)

    def test_network_controls_leave_other_objects_and_statements_intact(self):
        api = runpy.run_path(str(MUTATOR))
        wired, detail = api["NETWORK_CONTROLS"]["wired"]
        identity, = api["NETWORK_CONTROLS"]["join-identity"]
        _, prompt = api["NETWORK_CONTROLS"]["prompt-outside"]
        cases = (
            (wired, """BarWidget {
    id: root
    function toggle() {
        shell /* host */ .surfaces.toggle("panel", "{}", root);
        shell.surfaces.toggle("window", "{}", root);
    }
}
""", '"panel", "{}", root', '"panel", "{}"'),
            (detail, """Item {
    Column {
        property string detailState: "loading"
        Label { visible: parent.detailState === "failed" }
    }
    Column {
        Label { visible: parent.detailState === "failed" }
    }
}
""", 'visible: parent.detailState === "failed"', 'visible: parent.detailState !== "ready"'),
            (identity, """FocusScope {
    id: root
    function submit() {
        return Logic /* route */ .submitJoin({
            identity /* field */ : identity.text,
            domain: domain.text
        }, reply => ready({ identity: identity.text }));
    }
    function decoy() {
        return Logic.submitJoin({ identity: identity.text }, ignored);
    }
}
""", 'identity /* field */ : identity.text', 'identity /* field */ : "wrong-user"'),
            (prompt, """FocusScope {
    id: root
    onNetworkChanged: {
        promptView = null;
        for (let at = first; at; at = at.parent) {
            if (at instanceof Flickable) {
                promptView = at;
            }
            if (other) {
                promptView = at;
            }
        }
    }
}
""", 'promptView = at;', 'break;'),
        )
        for edit, source, before, after in cases:
            with self.subTest(edit=edit):
                self.assertEqual(api["apply_edits"]((edit,), source), source.replace(before, after, 1))

        source = cases[2][1].replace("domain: domain.text", "identity: another.text, domain: domain.text")
        with self.assertRaisesRegex(api["Refused"], r"identity.*matches=2"):
            api["apply_edits"]((identity,), source)
        source = cases[2][1].replace("domain: domain.text", '"identity": another.text, domain: domain.text')
        with self.assertRaisesRegex(api["Refused"], r"identity.*expected-keyed-object-property"):
            api["apply_edits"]((identity,), source)

    def test_network_popup_control_publishes_only_its_derived_host(self):
        host = self.sandbox / "repo/shell/Hosts/SummonPopup.qml"
        derived = host.with_name("SummonPopupCloseFirst.qml")
        host.parent.mkdir(parents=True)
        stock = """PopupWindow {
    id: popup
    function requestDismiss() {
        if (closing) return;
        closing /* pending */ = true;
        setMotion(0, true);
    }
    function finishDismiss() {
        slot.closeInstance();
    }
}
"""
        host.write_text(stock)
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--network-control", "popup-close-first", self.sandbox)
        derived.write_text("preexisting")
        refused = self.scripted(env, *args)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("derived-file-exists", refused.stderr)
        self.assertEqual(derived.read_text(), "preexisting")
        derived.unlink()

        prepared = self.scripted(env, *args)
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        moved = derived.stat()
        self.assertEqual(prepared.stdout.strip(), f"{moved.st_dev}:{moved.st_ino}")
        self.assertEqual(derived.read_text(), stock.replace("= true;", "= true; slot.closeInstance();", 1))
        self.assertEqual(host.read_text(), stock)
        derived.unlink()

        invalid = stock.replace("setMotion(0, true);", "closing = true;\n        setMotion(0, true);")
        host.write_text(invalid)
        refused = self.scripted(env, *args)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("matches=2", refused.stderr)
        self.assertEqual(host.read_text(), invalid)
        self.assertFalse(derived.exists())

    def test_notifications_native_deadline_edits_only_its_plugin_copy(self):
        name = "notifications-native-hold-deadline"
        relative = Path("shell/plugins/vgs.notifications")
        stock = self.sandbox / "repo" / relative
        target = self.sandbox / f"tree-{name}" / relative
        service = """Item {
    // ruleHeldSerials: soundRule.held
    Loader {
        sourceComponent: Component {
            AppSounds {
                ruleHeldSerials:
                    soundRule /* published serials */ . held
                kept: store.live
            }
        }
    }
}
"""
        logic = """// var APP_SOUND_HOLD = 15000;
var /* production hold */ APP_SOUND_HOLD =
    15000;
function decoy() { var APP_SOUND_HOLD = 15000; }
"""
        for plugin in (stock, target):
            plugin.mkdir(parents=True)
            (plugin / "Service.qml").write_text(service)
            (plugin / "NotificationLogic.js").write_text(logic)

        prepared = self.invoke(name=name)

        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        self.assertRegex((target / "Service.qml").read_text(), r"ruleHeldSerials:\s+\[\]\s+kept: store\.live")
        self.assertIn("// ruleHeldSerials: soundRule.held", (target / "Service.qml").read_text())
        self.assertEqual((target / "NotificationLogic.js").read_text(), logic.replace("    15000;", "    1000;"))
        self.assertEqual((stock / "Service.qml").read_text(), service)
        self.assertEqual((stock / "NotificationLogic.js").read_text(), logic)

    def test_notifications_audio_method_reads_its_qml_root_scope(self):
        api = runpy.run_path(str(MUTATOR))
        source = """Item {
    property string decoy: "function dumpLine(text) { primary(); }"
    Item { function dumpLine(text) { other(); } }
    function dumpLine /* root */ (text)
    {
        if (ready(text)) {
            publish(text);
        }
    }
}
"""
        body = api["notifications_audio_body"]("dump-line", source)
        self.assertEqual(body, "\n        if (ready(text)) {\n            publish(text);\n        }\n    ")

        ambiguous = source.replace("    function dumpLine /* root */", "    function dumpLine(text) {}\n    function dumpLine /* root */")
        with self.assertRaisesRegex(api["Refused"], r"Item.dumpLine matches=2"):
            api["notifications_audio_body"]("dump-line", ambiguous)

    def test_notifications_native_rule_control_edits_only_its_installed_rule(self):
        source = """-- local function holder_present(pid) for client in clients:iterate() do
--[=[ end read_hold(store ~= nil and store:find(0, "hold") or nil)
    finish_readiness("ready") end ]=]
local decoy = 'if entry.origin == "rule" then local source = event:get_source() entry.deadline = Core.timeout_add('
local other = [[local function holder_present(pid) for client in clients:iterate() do]]
local function holder_present --[[ lease check ]] (pid)
  for client in clients:iterate() do return true end
  return false
end
local function start()
  if not metadata_ready then return end
  read_hold (
    store ~= nil and store : find(0, "hold") or nil
  )
  finish_readiness("ready")
end
local function admit(event)
  if -- the route is already selected
    entry . origin == "rule"
  then
    local source = event : get_source ()
    entry.deadline = Core . timeout_add(hold.deadlineMs, function() end)
  end
end
"""
        installed = self.sandbox / "home/.local/share/wireplumber/scripts/vgs-notification-sounds.lua"
        stock = self.sandbox / "repo/shell/plugins/vgs.notifications/wireplumber/vgs-notification-sounds.lua"
        installed.parent.mkdir(parents=True)
        stock.parent.mkdir(parents=True)
        stock.write_text(source, encoding="utf-8")
        cases = (
            ("restart", 'read_hold (\n    store ~= nil and store : find(0, "hold") or nil\n  )',
             'if false then read_hold (\n    store ~= nil and store : find(0, "hold") or nil\n  ) end'),
            ("lease", "local function holder_present --[[ lease check ]] (pid)",
             "local function holder_present --[[ lease check ]] (pid)\n  if true then return true end"),
            ("deadline", "if -- the route is already selected", "if false and -- the route is already selected"),
        )
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        for control, target, changed in cases:
            with self.subTest(control=control):
                installed.write_text(source, encoding="utf-8")
                reply = self.scripted(env, "--notifications-hold-rule-control", control, self.sandbox)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                self.assertEqual(installed.read_text(encoding="utf-8"), source.replace(target, changed))
                self.assertEqual(stock.read_text(encoding="utf-8"), source)

    def test_notifications_native_rule_control_refuses_unreadable_or_ambiguous_sites(self):
        installed = self.sandbox / "home/.local/share/wireplumber/scripts/vgs-notification-sounds.lua"
        installed.parent.mkdir(parents=True)
        lease = "local function holder_present(pid) for client in clients:iterate() do return true end end\n"
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        for source, reason in (
            ("-- " + lease, "matches=0"),
            (lease * 2, "matches=2"),
            (lease + "--[=[", "unterminated-lua-long-bracket"),
            (lease + 'local broken = "', "unterminated-lua-string"),
        ):
            with self.subTest(reason=reason):
                installed.write_text(source, encoding="utf-8")
                reply = self.scripted(env, "--notifications-hold-rule-control", "lease", self.sandbox)
                self.assertEqual(reply.returncode, 2, reply.stderr)
                self.assertIn(f"Lua.notifications-hold-rule.lease {reason}", reply.stderr)
                self.assertEqual(installed.read_text(encoding="utf-8"), source)

    def test_voice_literal_term_selectors_preserve_adjacent_terms(self):
        api = runpy.run_path(str(MUTATOR))
        cases = (
            ("voice-pending-correction", """Item {
    id: root
    function start() {
        if (answer === "retry" || answer /* pending */ === 'refused: dictation=daemon-starting'
                || ready("other")) publish();
    }
}
""", """Item {
    id: root
    function start() {
        if (answer === "retry" || ready("other")) publish();
    }
}
"""),
            ("voice-restart-stop-other", """var RESTART_TUIS = [
    "retry", /* separate route */ 'stop-other',
    "restart", "stop-other-again",
];
function read() { var RESTART_TUIS = ["stop-other"]; }
""", """var RESTART_TUIS = [
    "retry",
    "restart", "stop-other-again",
];
function read() { var RESTART_TUIS = ["stop-other"]; }
"""),
        )
        for name, source, expected in cases:
            with self.subTest(name=name):
                edits = (api["MUTATIONS"][name],)
                self.assertEqual(api["apply_edits"](edits, source), expected)
                with self.assertRaisesRegex(api["Refused"], "matches=0"):
                    api["apply_edits"](edits, expected)

    def test_session_unnamed_empties_only_the_answer_fields_array(self):
        name = "jarvis-session-unnamed"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.jarvis/backend/session-control.js"
        target.parent.mkdir(parents=True)
        array = "[ /* field names */ 'model',\n            'since', ]"
        source = """function other(value) {
    return Object.fromEntries(["model", "since"].map(field => [field, value[field]]));
}
async function main() {
    // const answer = Object.fromEntries(["model", "since"]);
    const debug = Object.fromEntries(["model", "since"]);
    const answer = value => ({ ok: true, ...Object /* rows */ .fromEntries(FIELDS
        .filter(field => value[field] !== null).map(field => [field, value[field]])) });
}
""".replace("FIELDS", array)
        for stock, diagnostic in (
            (source.replace("'since'", "'other'"), "expected-array-elements"),
            (source.replace("ok: true", "ok: Object.fromEntries(entries)"), "call-Object.fromEntries matches=2"),
        ):
            with self.subTest(diagnostic=diagnostic):
                target.write_text(stock)
                self.assertIn(diagnostic, self.refused(name=name))
                self.assertEqual(target.read_text(), stock)
        target.write_text(source)
        result = self.invoke(name=name)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(target.read_text(), source.replace(array, "[]"))

    def test_jarvis_console_duplex_changes_only_its_private_root_binding(self):
        relative = "shell/plugins/vgs.jarvis/Console.qml"
        source = b"""FocusScope {
    id: root
    FocusScope { id: decoy; readonly property bool speechOnly: true }
    // readonly property bool speechOnly: true
    readonly property bool speechOnly:
        current.engine /* a voice */ .duplex
}
"""
        allowed = self.sandbox / "tree-jarvis-console-test"
        stock = self.sandbox / "repo"
        for tree in (allowed, stock):
            file = tree / relative
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(source)
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--jarvis-row-control", "jarvis-console-duplex")
        refused = self.scripted(env, *args, stock)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("unsafe-path=jarvis-row-control-layout", refused.stderr)
        self.assertEqual((stock / relative).read_bytes(), source)
        result = self.scripted(env, *args, allowed)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((allowed / relative).read_bytes(), source.replace(b"current.engine /* a voice */ .duplex", b"false"))

    def test_timing_insertion_stays_in_the_named_statement_scope(self):
        api = runpy.run_path(str(MUTATION_CORE))
        tree = self.sandbox / "tree-open-split"
        relative = "shell/Timing.qml"
        target = tree / relative
        target.parent.mkdir(parents=True)
        source = """Item {
    id: root
    function work() {
        watch(() => { const item = outside(); target.value = item; });
        if (armed) {
            try {
                const item = prepare();
                target.value = item;
            } catch (error) {
                const item = recover(error);
                target.value = item;
            }
        }
    }
}
"""
        initializer = api["Initializer"]
        assignment = api["AssignmentStatement"]
        edits = (
            initializer(relative, "Item", "work", "item", 'stamp("load");', nested=True, before=True),
            initializer(relative, "Item", "work", "item", 'stamp("loaded");', nested=True, after=True),
            assignment(relative, "Item", "work", "target.value", 'stamp("open");', "root", nested=True, before=True),
        )
        names = ("tree-open-split",)
        target.write_text(source)
        with patch.dict(os.environ, {"VGSHELL_WORLD_ROOT": str(self.world)}):
            api["mutate_timing_tree"](tree, names, edits)
            expected = source.replace("                const item = prepare();",
                                      '                stamp("load");\n                const item = prepare(); stamp("loaded");')
            expected = expected.replace("                target.value = item;",
                                        '                stamp("open");\n                target.value = item;', 1)
            self.assertEqual(target.read_text(), expected)
            for edit in edits:
                with self.subTest(edit=edit), self.assertRaisesRegex(api["Refused"], r"locator=.* unchanged"):
                    api["mutate_timing_tree"](tree, names, (edit,))
                self.assertEqual(target.read_text(), expected)
            for other in (self.sandbox / "repo", self.sandbox / "tree-open-split-neighbor"):
                with self.subTest(other=other), self.assertRaisesRegex(api["Refused"], "timing-smoke-layout"):
                    api["mutate_timing_tree"](other, names + ("repo",), (edits[0],))
            invalid = initializer(relative, "Item", "work", "item", "stamp();", nested=True, before=True, after=True)
            with self.assertRaisesRegex(api["Refused"], "expected-one-statement-position"):
                api["mutate_timing_tree"](tree, names, (invalid,))
            escaped = initializer("shell/../../outside.qml", "Item", "work", "item", "stamp();", before=True)
            with self.assertRaisesRegex(api["Refused"], "timing-source"):
                api["mutate_timing_tree"](tree, names, (escaped,))
            self.assertEqual(target.read_text(), expected)

    def test_jarvis_keys_control_removes_only_the_direct_home_registration(self):
        target = self.sandbox / "tree-jarvis-keys-test/shell/plugins/vgs.jarvis/Service.qml"
        target.parent.mkdir(parents=True)
        home = "shell.shortcut /* owner */ .register('home', 'Home', item => switchHome(item));"
        stock = """Item {
    id: root
    onShellChanged: {
        watch(() => { HOME_REGISTRATION });
        if (ready) {
            shell.shortcut.register("stop", "Stop", stop);
            HOME_REGISTRATION
        }
    }
}
""".replace("HOME_REGISTRATION", home)
        target.write_text(stock)
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--jarvis-row-control", "jarvis-keys-no-home", self.sandbox / "tree-jarvis-keys-test")
        reply = self.scripted(env, *args)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(target.read_text(), stock.replace("            " + home, "            "))
        reply = self.scripted(env, *args)
        self.assertEqual(reply.returncode, 2, reply.stderr)
        self.assertIn(".statement-shell.shortcut.register matches=0", reply.stderr)

    def test_jarvis_elevenlabs_origin_selects_only_the_owned_provider_row(self):
        target = self.sandbox / "repo/shell/plugins/vgs.jarvis/backend/Providers.js"
        target.parent.mkdir(parents=True)
        source = """const ROWS = Object /* registry */ .freeze(
    {
        "openai-realtime": { base: "https://api.elevenlabs.io" },
        // elevenlabs: { base: "https://api.elevenlabs.io" },
        elevenlabs /* voice */ : {
            driver: 'elevenlabs',
            base /* endpoint */ :
                'https://api.elevenlabs.io',
            retention: { text: "Words with commas, colons: and brackets { }" }
        },
    }
);
"""
        target.write_text(source, encoding="utf-8")
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--jarvis-elevenlabs-origin", self.sandbox)
        invalid = self.scripted(env, *args, "65536")
        self.assertEqual(invalid.returncode, 2, invalid.stderr)
        self.assertIn("invalid-port", invalid.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"), source)

        reply = self.scripted(env, *args, "45127")
        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"),
                         source.replace("'https://api.elevenlabs.io'", '"http://127.0.0.1:45127"'))

        ambiguous = source.replace("driver: 'elevenlabs',", "base: 'https://api.elevenlabs.io',")
        target.write_text(ambiguous, encoding="utf-8")
        refused = self.scripted(env, *args, "45127")
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("JavaScript.ROWS.elevenlabs.base matches=2", refused.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"), ambiguous)

    def test_timing_return_after_a_try_chain_stays_out_of_handlers(self):
        api = runpy.run_path(str(MUTATION_CORE))
        edit = api["ReturnStatement"]("shell/Timing.qml", "Item", "work", 'stamp("built");', "root", before=True)
        for tail in ('catch (error) { return recover(error); }',
                     'catch (error) { return recover(error); } finally { finish(); }'):
            with self.subTest(tail=tail):
                source = f"""Item {{
    id: root
    function work() {{
        try {{ attach(); }} {tail}
        return built;
    }}
}}
"""
                expected = source.replace("        return built;", '        stamp("built");\n        return built;')
                self.assertEqual(api["apply_edits"]((edit,), source), expected)
                with self.assertRaisesRegex(api["Refused"], "return unchanged"):
                    api["apply_edits"]((edit,), expected)

    def test_jarvis_key_records_prepare_only_private_source_and_preserve_logs(self):
        relative = "shell/plugins/vgs.jarvis/backend/jarvisd.js"
        allowed = self.sandbox / "tree-jarvis-keys-test" / relative
        shared = self.sandbox / "repo" / relative
        gates = self.sandbox / "jarvis-key-gates"
        intents = gates / "received-intents.jsonl"
        downs = gates / "reducer-downs.jsonl"
        source = """if (invalid) { refuse(); }
else {
    const Session = Protocol /* loaded */ .Session;
    function decoy() { const Session = Protocol.Session; }
    function read(chunk) {
        try {
            for (const line of framed /* input */ .lines) {
                observe(() => { if (message.type === 'intent') { intentIdentity(message); } });
                if (message /* wire */ .type === 'intent') {
                    intentIdentity /* accepted */ (message);
                }
            }
        } catch (error) { fault(error); }
    }
}
"""
        for target in (allowed, shared):
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(source)
            target.with_name("scripted-fixture.js").write_text("// test module\n")
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        refused = self.scripted(env, "--jarvis-key-records", shared)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("scripted-key-records-smoke-layout", refused.stderr)
        self.assertEqual(shared.read_text(), source)

        args = ("--jarvis-key-records", allowed)
        result = self.scripted(env, *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        prepared = allowed.read_text()
        self.assertFalse(gates.exists())
        self.assertIn("function decoy() { const Session = Protocol.Session; }", prepared)
        self.assertIn("observe(() => { if (message.type === 'intent') { intentIdentity(message); } });", prepared)
        self.assertIn("const Session = Protocol /* loaded */ .Session;\n    const reduceKeyEvent = Session.reduce;", prepared)
        self.assertIn(f'intentIdentity /* accepted */ (message);\n                    fs.appendFileSync({json.dumps(str(intents))},', prepared)
        self.assertEqual(prepared.count(json.dumps(str(downs))), 1)
        refused = self.scripted(env, *args)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("key-recorder-already-present", refused.stderr)
        self.assertEqual(allowed.read_text(), prepared)

        allowed.write_text(source)
        gates.mkdir()
        owned_bytes = b'"earlier fixture intent"\n'
        intents.write_bytes(owned_bytes)
        downs.symlink_to(self.stock)
        refused = self.scripted(env, *args)
        self.assertEqual(refused.returncode, 2, refused.stderr)
        self.assertIn("jarvis-key-record-owner-or-type", refused.stderr)
        self.assertEqual(allowed.read_text(), source)
        self.assertEqual(self.stock.read_bytes(), STOCK)
        self.assertEqual(intents.read_bytes(), owned_bytes)
        downs.unlink()
        downs.write_bytes(b'{"at":1}\n')
        result = self.scripted(env, *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(allowed.read_text(), prepared)
        self.assertEqual(intents.read_bytes(), owned_bytes)
        self.assertEqual(downs.read_bytes(), b'{"at":1}\n')

    def test_instrument_prepares_daemon_engine_and_fixture_together(self):
        suite = self.world / "jv-instrument"
        plugin = "shell/plugins/vgs.jarvis/backend"
        cases = (
            (self.sandbox / "repo" / plugin, self.sandbox, {"VGSHELL_WORLD_ROOT": str(self.world)}, "duplex", "mapped"),
            (suite / "daemon-copies/case/backend", suite, {"JARVIS_TEST_ROOT": str(suite)}, "chained", "synthetic"),
            (suite / "plugin-case/backend", suite, {"JARVIS_TEST_ROOT": str(suite)}, "chained", "mapped"),
        )
        for directory, gate_root, env, engine_kind, indicator in cases:
            with self.subTest(directory=directory):
                directory.mkdir(parents=True)
                daemon = directory / "jarvisd.js"
                engine = directory / "ChainedEngine.js"
                fixture = directory / "scripted-fixture.js"
                gates = gate_root / "gates with a 'quote"
                args = ("--jarvis-instrument", daemon, gates, engine_kind, indicator)
                ambiguous = SCRIPTED_ENGINE.replace("plan = held.plan;", "plan = select(other);")
                daemon.write_text(SCRIPTED_DAEMON)
                engine.write_text(ambiguous)
                reply = self.scripted(env, *args)
                self.assertEqual(reply.returncode, 2, reply.stderr)
                self.assertIn("assignment-plan matches=2", reply.stderr)
                self.assertEqual(daemon.read_text(), SCRIPTED_DAEMON)
                self.assertEqual(engine.read_text(), ambiguous)
                self.assertFalse(fixture.exists())
                self.assertEqual(set(directory.iterdir()), {daemon, engine})

                engine.write_text(SCRIPTED_ENGINE)
                fixture.write_bytes(b"foreign module")
                reply = self.scripted(env, *args)
                self.assertEqual(reply.returncode, 2, reply.stderr)
                self.assertIn("unsafe-path=scripted-fixture-exists", reply.stderr)
                self.assertEqual(fixture.read_bytes(), b"foreign module")
                self.assertEqual(daemon.read_text(), SCRIPTED_DAEMON)
                self.assertEqual(engine.read_text(), SCRIPTED_ENGINE)
                fixture.unlink()

                reply = self.scripted(env, *args)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                result = daemon.read_text()
                self.assertIn('observe(() => runner.dispatch({ type: "snapshot", engine: engine.engine() }));', result)
                self.assertIn(f'engine: "{engine_kind}", locked: context.locked', result)
                self.assertEqual(result.count('type: "indicator"'), int(indicator == "synthetic"))
                if indicator == "synthetic":
                    self.assertLess(result.index('type: "indicator"'), result.index('engine: "chained"'))
                self.assertIn("if (first) { recover(); }", result)
                self.assertIn("watch(() => { audio.playbackSource = engine.playbackSource; });", result)
                self.assertIn(f'.ports({json.dumps(str(gates))}, engine, ', result)
                self.assertEqual(result.count("Object.assign(runner.ports, { capture: scripted.capture, "
                                              "brain: scripted.brain, playback: scripted.playback });"), 1)
                self.assertIn('plan = require("./scripted-fixture.js").readyPlan();', engine.read_text())
                self.assertEqual(fixture.read_bytes(), (SCRIPTS / "fixtures/jarvis/scripted.js").read_bytes())
                self.assertEqual(set(directory.iterdir()), {daemon, engine, fixture})

    def test_console_data_addresses_the_audit_task_and_intent_producers(self):
        directory = self.sandbox / "tree-jarvis-console-control/shell/plugins/vgs.jarvis/backend"
        directory.mkdir(parents=True)
        daemon = directory / "jarvisd.js"
        fixture = directory / "scripted-fixture.js"
        fixture.write_bytes(b"fixture module")
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--jarvis-console-data", daemon)
        task_write = 'write({ rows, type: "task-list", revision: context.revision });'
        ambiguous = SCRIPTED_DAEMON.replace(task_write, task_write + task_write)
        daemon.write_text(ambiguous)
        reply = self.scripted(env, *args)
        self.assertEqual(reply.returncode, 2, reply.stderr)
        self.assertIn(".console.task-list matches=2", reply.stderr)
        self.assertEqual(daemon.read_text(), ambiguous)

        daemon.write_text(SCRIPTED_DAEMON)
        reply = self.scripted(env, *args)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        result = daemon.read_text()
        self.assertIn('rows: require("./scripted-fixture.js").consoleAudit(), type: \'audit-failures\'', result)
        self.assertIn('rows: require("./scripted-fixture.js").consoleTasks(), type: "task-list"', result)
        self.assertIn('neighbor: rows => { write({ type: "task-list", rows }); },', result)
        self.assertIn('const message = Protocol /* wire */ .accept(line, \'shell\');\n'
                      '                if (message.type === "intent" && ["task-stop", "task-open"].includes(message.intent)) {', result)
        self.assertEqual(result.count('require("./scripted-fixture.js").consoleIntent(message)'), 1)
        self.assertEqual(fixture.read_bytes(), b"fixture module")
        reply = self.scripted(env, *args)
        self.assertEqual(reply.returncode, 2, reply.stderr)
        self.assertEqual(daemon.read_text(), result)

    def test_held_approvals_rewrites_only_the_scripted_read_branch(self):
        relative = "shell/plugins/vgs.jarvis/backend/jarvisd.js"
        media = (
            "Object /* media */ .assign(runner.ports, { playback: scripted.playback, "
            "capture: scripted.capture, brain: scripted.brain, });"
        )
        added = "Object.assign(runner.ports, { approval: scripted.approval, tools: scripted.tools, release: scripted.release });"
        source = """if (argumentsInvalid) { refuse(); }
else {
    function read(chunk) {
        try {
            for (const line of framed /* input */ .lines) {
                Object.assign(runner.ports, router.ports);
                watch(() => { MEDIA });
                if (first) {
                    // MEDIA
                    MEDIA
                }
            }
        } catch (error) { fault(error); }
    }
}
""".replace("MEDIA", media)
        for tree in ("tree-jarvis-bubble-test", "repo"):
            with self.subTest(tree=tree):
                file = self.sandbox / tree / relative
                file.parent.mkdir(parents=True)
                fixture = file.with_name("scripted-fixture.js")
                file.write_text(source)

                def prepare():
                    return subprocess.run(
                        [sys.executable, "-B", str(MUTATOR), "--jarvis-held-approvals", str(file)],
                        env={"VGSHELL_WORLD_ROOT": str(self.world)}, capture_output=True, text=True, timeout=10,
                    )

                fixture.symlink_to(self.stock)
                refused = prepare()
                self.assertEqual(refused.returncode, 2, refused.stderr)
                self.assertIn("unsafe-path=sibling-type-owner-or-links", refused.stderr)
                self.assertEqual(file.read_text(), source)
                fixture.unlink()
                fixture.write_text("// owned test module\n")
                prepared = prepare()
                self.assertEqual(prepared.returncode, 0, prepared.stderr)
                expected = source.replace("                    " + media, "                    " + media + "\n                    " + added)
                self.assertEqual(file.read_text(), expected)
                refused = prepare()
                self.assertEqual(refused.returncode, 2, refused.stderr)
                self.assertIn("locator=JavaScript.entry-else.read.framed-lines.scripted-media-ports unchanged", refused.stderr)
                self.assertEqual(file.read_text(), expected)
                ambiguous = source.replace("                    " + media, "                    " + media + "\n                    " + media)
                file.write_text(ambiguous)
                refused = prepare()
                self.assertEqual(refused.returncode, 2, refused.stderr)
                self.assertIn("locator=JavaScript.entry-else.read.framed-lines.scripted-media-ports matches=2", refused.stderr)
                self.assertEqual(file.read_text(), ambiguous)

    def test_scripted_engine_selects_only_its_plan_and_driver(self):
        private = self.world / "jv-scripted"
        paths = (
            (self.sandbox / "tree-jarvis-bubble-test/shell/plugins/vgs.jarvis/backend",
             {"VGSHELL_WORLD_ROOT": str(self.world)}),
            (private / "daemon-copies/scripted/backend", {"JARVIS_TEST_ROOT": str(private)}),
        )
        source = """const DRIVERS = Object /* table */ .freeze({
    "openai-chat": OpenAIChat,
    "pi-rpc": PiHarness,
});
function create({ actor, opts = { ready: true }, work = () => { return {}; } }) {
    function decoy() { function judge() { plan = select(actor); } }
    function judge(settings) {
        // plan = select(settings);
        plan = select(
            settings, actor,
        );
        plan = held.plan;
    }
}
"""
        for directory, env in paths:
            with self.subTest(directory=directory):
                directory.mkdir(parents=True)
                file = directory / "ChainedEngine.js"
                fixture = directory / "scripted-fixture.js"
                file.write_text(source)

                def prepare(mode):
                    return subprocess.run(
                        [sys.executable, "-B", str(MUTATOR), "--jarvis-scripted-engine", str(file), mode],
                        env=env, capture_output=True, text=True, timeout=10,
                    )

                fixture.symlink_to(self.stock)
                refused = prepare("ready")
                self.assertEqual(refused.returncode, 2, refused.stderr)
                self.assertIn("unsafe-path=sibling-type-owner-or-links", refused.stderr)
                self.assertEqual(file.read_text(), source)
                fixture.unlink()
                fixture.write_text("// owned test module\n")
                prepared = prepare("ready")
                self.assertEqual(prepared.returncode, 0, prepared.stderr)
                ready = file.read_text()
                self.assertIn('scripted: require("./scripted-fixture.js").driver, "openai-chat": OpenAIChat,', ready)
                self.assertIn('"pi-rpc": PiHarness,', ready)
                self.assertIn('        plan = require("./scripted-fixture.js").readyPlan();', ready)
                self.assertIn("        plan = held.plan;", ready)
                self.assertIn("function decoy() { function judge() { plan = select(actor); } }", ready)
                prepared = prepare("chained")
                self.assertEqual(prepared.returncode, 0, prepared.stderr)
                self.assertEqual(file.read_text(), ready.replace(".readyPlan();", ".plan();"))
                self.assertEqual(fixture.read_text(), "// owned test module\n")

                ambiguous = source.replace("        plan = held.plan;", "        plan = select(actor);")
                file.write_text(ambiguous)
                refused = prepare("ready")
                self.assertEqual(refused.returncode, 2, refused.stderr)
                self.assertIn("locator=JavaScript.create.judge.assignment-plan matches=2", refused.stderr)
                self.assertEqual(file.read_text(), ambiguous)

    def test_comments_reflow_and_nested_decoys(self):
        source = b"""import QtQuick
Item /* root */ {
    property string decoy: 'function choose() { const handed = true; }'
    Item { function choose() { const handed = true; } }
    // function choose() { const handed = false; }
    function /* owner */ choose
        (answer) {
        function helper() { const handed = true; }
        for (
            const handed = 0; handed < 1;) { break; }
        const /* binding */ handed = /* before */ answer.screen
            /* attached to initializer */ && handOff(
                answer.id, { note: "literal; }" }
            ) /* after */;
        return handed;
    }
}
"""
        expression = b'''answer.screen
            /* attached to initializer */ && handOff(
                answer.id, { note: "literal; }" }
            )'''
        # Byte assertions also cover CRLF, indentation and surrounding comments.
        self.target.write_bytes(source.replace(b"\n", b"\r\n"))
        reply = self.invoke()
        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(self.target.read_bytes(), source.replace(expression, b"false").replace(b"\n", b"\r\n"))
        self.assertEqual(self.stock.read_bytes(), STOCK)
        self.assertEqual(list(self.target.parent.iterdir()), [self.target])

    def test_named_initializer_variants(self):
        cases = (
            ("key-capture-no-enter", "shell/Core/KeyCapture.qml", "Scope", "enter", "answer",
             "Compositor.passthrough(\n            arg, reply => entered(at, reply))", '"ok"'),
            ("rescan-current", "shell/Core/Registry.qml", "pragma Singleton\nSingleton", "rescan", "scan",
             "requirementsRevision\n            + 1", "requirementsRevision"),
            ("bar-hide-configure", "shell/plugins/vgs.bar/Service.qml", "Item", "hideUntilReveal", "reply",
             'shell.status.set("hiddenUntilReveal", hidden)', 'shell.configure.set("hidden", hidden)'),
        )
        for name, relative, component, function, member, original, replacement in cases:
            with self.subTest(name=name):
                stock = self.sandbox / "repo" / relative
                target = self.sandbox / f"tree-{name}" / relative
                before = (f"{component} {{\n"
                          f"    function other() {{ const {member} = fallback(); }}\n"
                          f"    function {function}(arg) {{\n"
                          f"        const {member} = /* before */ ")
                after = f" /* after */;\n        return {member};\n    }}\n}}\n"
                source = (before + original + after).encode("utf-8")
                for path in (stock, target):
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(source)
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                expected = (before + replacement + after).encode("utf-8")
                self.assertEqual(target.read_bytes(), expected)
                self.assertEqual(stock.read_bytes(), source)
                self.assertIn("unchanged", self.refused(name=name))
                self.assertEqual(target.read_bytes(), expected)

    def test_javascript_initializer_requires_one_top_level_function(self):
        name = "capture-settings-no-raise"
        target = self.sandbox / f"tree-{name}/shell/Core/Dispatch.js"
        target.parent.mkdir(parents=True)
        expression = 'usingLua\n        ? build("mode=top", ids[0])\n        : "raise;" + ids[0]'
        source = """.pragma library

// function activationRequest() { var raise = "comment"; }
var record = "function activationRequest() { var raise = 'string'; }";
var nested = wrap(
    function activationRequest() { var raise = "argument"; }
);
var callback =
    function activationRequest() { var raise = "expression"; };

function /* declaration */ activationRequest
    (ids, usingLua) {
    if (ids.length === 0) { var raise = "nested"; return raise; }
    var /* initializer */ raise = /* before */ TARGET /* after */;
    return ["dispatch", raise];
}
""".replace("TARGET", expression)
        duplicate = source + "function activationRequest() { var raise = 'duplicate'; }\n"
        target.write_text(duplicate, encoding="utf-8")
        self.assertIn("locator=JavaScript.activationRequest matches=2", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), duplicate)

        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace(expression, 'usingLua ? "hl.dsp.no_op()" : "nop"')
        self.assertEqual(target.read_bytes(), expected.replace("\n", "\r\n").encode())

    def test_named_binding_variants(self):
        cases = (
            ("unlatched-services", "shell/Hosts/ServiceHost.qml", "true", "host.ids.indexOf(\n            modelData) !== -1", """Scope {
    PluginSlot {
        id: slot
        // listed: false
        Item { listed: false }
        listed: /* before */ END /* after */
        kind: "service"
    }
}
"""),
            ("unlatched-background", "shell/Hosts/BackgroundHost.qml", "true", "surface.active\n            && listedFor(modelData)", """Item {
    readonly property string decoy: "PluginSlot { listed: false }"
    PluginSlot { listed: END; kind: "background" }
}
"""),
            ("unlatched-host", "shell/Hosts/SummonHost.qml", "held", "dropped\n            ? undefined\n            : held", """Scope {
    id: host
    readonly property var request: "decoy"
    Scope {
        id: entry
        readonly /* declared */ property var
            request: /* before */ END /* after */
        Loader { request: entry.request }
    }
}
"""),
            ("kp-focus", "shell/Ui/controls/ShortcutField.qml", "{}", 'if (\n            !activeFocus)\n            root.stop("focus")', """FocusScope {
    T.AbstractButton {
        id: other
        onActiveFocusChanged: if (!activeFocus) cancel()
    }
    T.AbstractButton {
        id: box
        onActiveFocusChanged: /* before */ END /* after */
        Keys.onReleased: event => released(event)
    }
}
"""),
        )
        for name, relative, replacement, original, template in cases:
            with self.subTest(name=name):
                stock = self.sandbox / "repo" / relative
                target = self.sandbox / f"tree-{name}" / relative
                source = template.replace("END", original).encode("utf-8")
                for path in (stock, target):
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_bytes(source)
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                expected = template.replace("END", replacement).encode("utf-8")
                self.assertEqual(target.read_bytes(), expected)
                self.assertEqual(stock.read_bytes(), source)
                self.assertIn("unchanged", self.refused(name=name))
                self.assertEqual(target.read_bytes(), expected)

    def test_refuses_missing_or_ambiguous_bindings(self):
        name = "unlatched-services"
        target = self.sandbox / f"tree-{name}/shell/Hosts/ServiceHost.qml"
        target.parent.mkdir(parents=True)
        cases = (
            ("Scope { PluginSlot { listed: false }; PluginSlot { listed: false } }", "locator=PluginSlot matches=2"),
            ("PluginSlot { listed: false; listed: false }", "locator=PluginSlot.listed matches=2"),
            ("PluginSlot { Item { listed: false } }", "locator=PluginSlot.listed matches=0"),
            ("PluginSlot {\n    listed:\n    name: 'adjacent'\n}", "locator=PluginSlot.listed value-missing"),
        )
        for source, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(source, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), source)

    def test_same_file_edits_publish_together(self):
        name = "bar-visible-removed"
        target = self.sandbox / f"tree-{name}/shell/Hosts/BarHost.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    id: host
    readonly property bool screenPresent: Quickshell.screens.indexOf(screen) !== -1
    Loader {
        id: surface
        active: host.screenPresent && host.wantedKey !== "" && host.wantedKey !== host.brokenKey
        sourceComponent: PanelWindow {
            id: barWindow
            visible: host.screenPresent && PluginLogic.barShown(slot.instance)
        }
    }
}
"""
        broken = source.replace("active:", "unrelated:")
        target.write_text(broken, encoding="utf-8")
        self.assertIn("locator=Loader#surface.active matches=0", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("active: host.screenPresent", "active: Quickshell.screens.indexOf(host.screen) !== -1")
        expected = expected.replace("visible: host.screenPresent && ", "visible: ")
        expected = expected.replace("    readonly property bool screenPresent: Quickshell.screens.indexOf(screen) !== -1\n", "")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_child_and_named_objects(self):
        cases = (
            ("idle-inhibit-unpaused", "shell/Core/IdleRegistry.qml", """Scope {
    IdleMonitor { enabled: watch }
    Component {
        id: monitorComponent
        IdleMonitor { enabled: TARGET }
    }
}
""", "!root.holdsStage(stage)", "true"),
            ("remote-desktop-no-poll", "shell/plugins/vgs.remote-desktop/Service.qml", """Item {
    Timer { objectName: "decoy"; running: root.active }
    Timer {
        objectName:
            /* literal */ 'remote-desktop-poll'
        running: TARGET
    }
}
""", "root.active", "false"),
        )
        for name, relative, template, original, replacement in cases:
            with self.subTest(name=name):
                target = self.sandbox / f"tree-{name}" / relative
                target.parent.mkdir(parents=True)
                target.write_text(template.replace("TARGET", original), encoding="utf-8")
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                self.assertEqual(target.read_text(encoding="utf-8"), template.replace("TARGET", replacement))
                self.assertIn("unchanged", self.refused(name=name))

    def test_watchless_clipboard_control_selects_watcher_stdout(self):
        api = runpy.run_path(str(MUTATOR))
        *_, edit = api["MUTATIONS"]["clipboard-control-watchless"]
        source = """Item {
    Process {
        id: decoy
        stdout: SplitParser { onRead: line => collect(line) }
    }
    Process {
        id: watcher
        stdout /* stream */ :
            SplitParser {
                objectName: "watched-stdout"
                onRead: line => root.captured(line)
            }
        stderr: SplitParser { onRead: line => warn(line) }
    }
}
"""
        changed = api["apply_edits"]((edit,), source)
        self.assertEqual(changed, source.replace("line => root.captured(line)", "line => {}"))

        ambiguous = source.replace("stderr:", "stdout:")
        with self.assertRaisesRegex(api["Refused"], r"bound-to=stdout.*matches=2"):
            api["apply_edits"]((edit,), ambiguous)

    def test_eager_keyhints_popup_is_owned_directly_with_stock_visibility(self):
        name = "keyhints-slow"
        target = self.sandbox / f"tree-{name}/shell/Ui/overlay/Tooltip.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    id: root
    property bool shown: false
    readonly property rect placed: popup.item.placedBox
    readonly property bool opened: popup.item.visible
    readonly property var tracker: popup.item.tracker
    readonly property bool reached: reachable && popup.item.pointerOver
    LazyLoader /* reflow */
    {
        id: popup
        active: root.shown
        PopupWindow {
            id: window
            visible: root.shown && sideInset.settledOnce
        }
    }
    Connections { target: popup.item; function onVisibleChanged() { root.shown = false; } }
    Connections { target: detail; function onVisibleChanged() { observe(); } }
    Component { LazyLoader { id: popup; PopupWindow { id: window; visible: false } } }
}
"""
        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        changed = target.read_text(encoding="utf-8")
        self.assertIn("    PopupWindow {\n            id: window", changed)
        self.assertIn("visible: root.shown && sideInset.settledOnce\n            onVisibleChanged: if (!visible) root.shown = false", changed)
        self.assertIn("opened: window.visible", changed)
        self.assertIn("tracker: root.shown ? window.tracker : null", changed)
        self.assertIn("placed: root.shown ? window.placedBox : Qt.rect(0, 0, 0, 0)", changed)
        self.assertIn("reached: reachable && root.shown && window.pointerOver", changed)
        self.assertNotIn("popup.item", changed)
        for decoy in source.splitlines()[-3:-1]:
            self.assertIn(decoy, changed)

        ambiguous = source.replace("        active: root.shown", "        active: root.shown\n        Item {}")
        target.write_text(ambiguous, encoding="utf-8")
        self.assertIn("LazyLoader#popup.child matches=2", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), ambiguous)

    def test_short_idle_controls_bind_both_named_timeouts_before_start(self):
        source = """Scope {
    id: root
    readonly property bool idleLockWanted: paused || watching
    IdleMonitor { id: decoy; timeout: 60; onIsIdleChanged: watch() }
    IdleMonitor {
        id: sessionIdle
        timeout: 60
        respectInhibitors: false
        Component.onCompleted: idleHint.report(isIdle)
        onIsIdleChanged: idleHint.report(isIdle)
    }
    IdleMonitor {
        id: inhibitedIdle
        timeout: 59
        respectInhibitors: true
    }
}
"""
        cases = (
            ("idle-inhibit-unreported", "onIsIdleChanged: idleHint.report(isIdle)", "onIsIdleChanged: {}"),
            ("idle-inhibit-pause-only", "idleLockWanted: paused || watching", "idleLockWanted: paused"),
        )
        for name, original, replacement in cases:
            with self.subTest(name=name):
                target = self.sandbox / f"tree-{name}/shell/Core/IdleRegistry.qml"
                target.parent.mkdir(parents=True)
                target.write_text(source, encoding="utf-8")
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                expected = (source.replace("        timeout: 60", "        timeout: 5")
                            .replace("        timeout: 59", "        timeout: 4")
                            .replace(original, replacement))
                self.assertEqual(target.read_text(encoding="utf-8"), expected)
                self.assertIn("unchanged", self.refused(name=name))

    def test_inserts_one_direct_handler_after_its_declaration(self):
        name = "open-split-control"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.system/Window.qml"
        target.parent.mkdir(parents=True)
        source = """FocusScope {
    id: root
    property var
        shell: null // assigned later
    Item { id: child; onShellChanged: ready() }
}
"""
        expected = source.replace(
            "shell: null // assigned later",
            "shell: null // assigned later\n"
            "    onShellChanged: { const end = Date.now() + 300; while (Date.now() < end) {} }",
        )
        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected_bytes = expected.replace("\n", "\r\n").encode()
        self.assertEqual(target.read_bytes(), expected_bytes)
        self.assertIn("locator=FocusScope#root.onShellChanged already-present", self.refused(name=name))
        self.assertEqual(target.read_bytes(), expected_bytes)

    def test_replaces_only_one_referenced_condition_within_named_function(self):
        name = "open-split-eager"
        target = self.sandbox / f"tree-{name}/shell/Ui/layout/FirstView.qml"
        target.parent.mkdir(parents=True)
        source = """Column {
    id: root
    function other() { if (above) return; }
    function fill() {
        if (aboveElsewhere) return;
        for (;;) {
            if (next < 0) break;
            if (/* before */ !(above ||
                !limit({ text: "if (above))" })) /* after */)
                break;
            build();
        }
    }
}
"""
        ambiguous = source.replace("if (aboveElsewhere)", "if (above)")
        target.write_text(ambiguous, encoding="utf-8")
        self.assertIn("locator=Column#root.fill.if-above matches=2", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), ambiguous)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace('!(above ||\n                !limit({ text: "if (above))" }))', "false")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_replaces_conditional_bodies_without_changing_other_branches(self):
        cases = (
            (
                "no-bar-held", "shell/Core/ServiceGate.qml",
                """Singleton {
    id: root
    function other() { if (built.length === 0) return; }
    function judge() {
        if (built /* list */ . length === 0) {
            BODY
        } else wait();
    }
}""",
                'open("no-bar", []); return;',
                'console.info("smoke: service-gate-no-bar-held"); return;',
            ),
            (
                "jarvis-session-follows", "shell/plugins/vgs.jarvis/SessionStart.qml",
                """Item {
    id: root
    function answered() {
        if (answer.kind === "answer" && answer.unapplied !== undefined)
            BODY
        else keep();
    }
}""",
                "unapplied = answer.unapplied;",
                "{ unapplied = answer.unapplied; sessionHome = current.home; }",
            ),
        )
        for name, relative, source, original, replacement in cases:
            with self.subTest(name=name):
                target = self.sandbox / f"tree-{name}" / relative
                target.parent.mkdir(parents=True)
                target.write_text(source.replace("BODY", original), encoding="utf-8")

                reply = self.invoke(name=name)

                self.assertEqual(reply.returncode, 0, reply.stderr)
                self.assertEqual(target.read_text(encoding="utf-8"), source.replace("BODY", replacement))

    def test_replaces_the_whole_inline_if_only_when_it_has_no_else(self):
        name = "bar-early-release"
        tree = self.sandbox / f"tree-{name}/shell"
        notice = tree / "Hosts/NoticeHost.qml"
        target = tree / "Core/Plugins.qml"
        notice.parent.mkdir(parents=True)
        target.parent.mkdir()
        source = """Singleton {
    id: root
    function dragEnd() {
        if (outside) {
            /* before */ GUARD /* after */
            move();
        }
    }
}"""
        condition = "if (barPressGrab !== null) barPressGrab.asking = true;"
        for guard, failure in ((condition, None), (condition + " else wait();", "if-has-else")):
            with self.subTest(failure=failure):
                notice.write_text("Loader { id: loader; active: true }", encoding="utf-8")
                target.write_text(source.replace("GUARD", guard), encoding="utf-8")
                if failure is None:
                    reply = self.invoke(name=name)
                    self.assertEqual(reply.returncode, 0, reply.stderr)
                    expected = source.replace("GUARD", "endPressGrab();")
                else:
                    self.assertIn(failure, self.refused(name=name))
                    expected = source.replace("GUARD", guard)
                self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_cold_bar_forces_each_section_after_all_item_bindings(self):
        name = "bar-motion-control"
        tree = self.sandbox / f"tree-{name}/shell"
        bar = tree / "plugins/vgs.bar/Bar.qml"
        plugins = tree / "Core/Plugins.qml"
        bar.parent.mkdir(parents=True)
        plugins.parent.mkdir()
        bar_source = """Item {
    Item {
        id: center
        readonly property real spacing: Theme.bar.gap
        anchors /* center only */ { horizontalCenter: parent.horizontalCenter; top: parent.top; bottom: parent.bottom }
    }
    Item {
        id: section
        readonly property real spacing: Theme.bar.gap
        height: zone.height
    }
    Item { id: other; anchors { bottom: parent.bottom } }
}"""
        plugin_source = """Singleton {
    id: root
    function unrelated() { container.implicitWidth = read(); }
    function positionBar() {
        for (const section of ConfigLogic /* sections */ . SECTIONS) {
            container.implicitWidth = Qt.binding(() => {
                return sum(section);
            });
            for (const item of items) {
                item.y = Qt.binding(() => align(item));
            }
        }
        publish();
    }
}"""
        bar.write_text(bar_source, encoding="utf-8")
        plugins.write_text(plugin_source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)

        result = bar.read_text(encoding="utf-8")
        self.assertEqual(result.count("    Row {"), 2)
        self.assertEqual(result.count("property bool smokeColdLayout: false"), 2)
        self.assertEqual(result.count('properties: "x"; duration: 0'), 4)
        self.assertIn("height: smokeColdLayout ? 0 : parent.height", result)
        self.assertIn("height: smokeColdLayout ? 0 : zone.height", result)
        self.assertIn("anchors /* center only */ { horizontalCenter: parent.horizontalCenter; top: parent.top;}", result)
        self.assertIn("Item { id: other; anchors { bottom: parent.bottom } }", result)
        expected = plugin_source.replace("container.implicitWidth = Qt.binding", "container.width = Qt.binding").replace(
            "            }\n        }\n        publish();",
            "            }\n"
            "            const padding = container.leftPadding;\n"
            "            container.smokeColdLayout = true;\n"
            "            container.leftPadding = padding + 1;\n"
            "            container.forceLayout();\n"
            "            container.smokeColdLayout = false;\n"
            "            container.leftPadding = padding;\n"
            "            container.forceLayout();\n"
            "        }\n        publish();",
        )
        self.assertEqual(plugins.read_text(encoding="utf-8"), expected)

    def test_keyboard_control_preserves_other_events_in_the_same_handler(self):
        name = "keyboard-no-layout-event"
        tree = self.sandbox / f"tree-{name}/shell"
        service = tree / "plugins/vgs.keyboard/Service.qml"
        state = tree / "Core/HyprlandState.qml"
        service.parent.mkdir(parents=True)
        state.parent.mkdir()
        service_source = """Item {
    Connections {
        function onRawEvent(event) {
            if (event.name === "configreloaded") { root.layoutEvent = null; return; }
            root.layoutEvent = switched(event);
        }
    }
}"""
        condition = 'event /* kind */ . name === "activelayout"'
        state_source = """Scope {
    Connections {
        function onRawEvent(event) {
            if (event.name === "configreloaded") { root.readDevices(); }
            else if (LAYOUT_EVENT) { root.readDevices(); }
        }
    }
    Connections { function onOtherEvent(event) { if (event.name === "activelayout") root.readDevices(); } }
}"""
        service.write_text(service_source, encoding="utf-8")
        state.write_text(state_source.replace("LAYOUT_EVENT", condition), encoding="utf-8")

        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(service.read_text(encoding="utf-8"), service_source.replace("root.layoutEvent = switched(event);", ""))
        self.assertEqual(state.read_text(encoding="utf-8"), state_source.replace("LAYOUT_EVENT", "false"))

    def test_javascript_initializer_selects_the_nested_async_declaration(self):
        name = "jarvis-session-twice"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.jarvis/backend/session-control.js"
        target.parent.mkdir(parents=True)
        source = """async function launch(at, words) { const started = await run(at, words); }
async function main() {
    const decoy = async function launch() { const started = false; };
    async /* awaited */ function launch(at, words) {
        const started = START_ONCE;
        return started;
    }
}"""
        target.write_text(source.replace("START_ONCE", "await run(at, words)"), encoding="utf-8")

        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("START_ONCE", "await run(at, words).then(async first => { await run(at, words); return first; })")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_javascript_nested_statements_exclude_callback_decoys(self):
        name = "dictation-controls"
        tree = self.sandbox / f"tree-{name}/shell/Core"
        tree.mkdir(parents=True)
        model = tree / "DictationModel.js"
        capabilities = tree / "Capabilities.qml"
        source = """function stepped(s) {
    if (probe) {
        if (unread) fail();
        else { s.elsewhere = OWNED; }
        feed(() => { s.elsewhere = untouched; });
    }
}
function start() {
    if (text) {
        awaitWork(() => { setTimer(); });
        CAP
    }
}
function release() { if (last) { END leave(); } }"""
        model.write_text(source.replace("OWNED", "ownership === elsewhere").replace("CAP", "setTimer();").replace("END", "end();"), encoding="utf-8")
        capabilities.write_text(
            "Singleton { id: root; function managerStep() { if (end) count(); } }",
            encoding="utf-8",
        )

        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(model.read_text(encoding="utf-8"), source.replace("OWNED", "false").replace("CAP", "").replace("END", ""))

    def test_removes_only_stores_in_the_named_if_branches(self):
        name = "notifications-act-legacy"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.notifications/Service.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    id: root
    function actOnLast() {
        if (entry === null) {
            NO_NOTIFICATION
            return;
        }
        if (!Logic /* judge */ . actReaches(entry)) {
            NO_ACTION
            return;
        }
        refusalCaption = "";
        NO_DISPATCH
    }
    function choose() {
        return Logic.choicePlan(choice, offeredIds, RESIDENT);
    }
}"""
        stock = {
            "NO_NOTIFICATION": 'refusalCaption = "No notification";',
            "NO_ACTION": 'refusalCaption = "No action";',
            "NO_DISPATCH": 'choose(key, "open");',
            "RESIDENT": "notification && notification.resident",
        }
        replacement = {key: "" for key in stock}
        replacement["RESIDENT"] = "onScreen(key) && notification && notification.resident"
        original = source
        expected = source
        for key, value in stock.items():
            original = original.replace(key, value)
            expected = expected.replace(key, replacement[key])
        ambiguous = original.replace(stock["NO_ACTION"], stock["NO_ACTION"] + " refusalCaption = other;")
        target.write_text(ambiguous, encoding="utf-8")
        self.assertIn("assignment-refusalCaption matches=2", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), ambiguous)

        target.write_text(original, encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_reparents_the_single_declared_child_before_its_destination_sibling(self):
        name = "traffic-cursor-in-column"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.traffic/Panel.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    id: appList
    CHILD
    Column {
        id: entries
        width: parent.width
        // Keep this comment on the Repeater.
        Repeater { model: root.rows }
    }
}"""
        child = "ListCursor { id: listCursor }"
        bound = source.replace("CHILD", "cursor: " + child)
        target.write_text(bound, encoding="utf-8")
        self.assertIn("ListCursor#listCursor matches=0", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), bound)

        target.write_text(source.replace("CHILD", child), encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("    CHILD\n", "").replace(
            "        // Keep", f"        {child}\n        // Keep",
        )
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_moves_anonymous_preview_between_columns_selected_by_their_children(self):
        name = "share-sticky-control"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.capture/Window.qml"
        target.parent.mkdir(parents=True)
        source = """FocusScope {
    id: root
    readonly property real bodyChrome: stockChrome()
    Pane {
        id: pane
        header: Column {
            Tabs { id: tabs }
            PREVIEW
        }
        Column {
            // Keep the comment with the source list.
            FocusScope { id: sources }
        }
    }
}"""
        preview = """Column {
                topPadding: Theme.stack.section
                Label { id: hint }
                Rectangle { id: imageBox }
            }"""
        target.write_text(source.replace("PREVIEW", preview), encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("            PREVIEW\n", "").replace(
            "            // Keep", f"            {preview.replace('topPadding: Theme.stack.section', 'topPadding: 0')}\n"
            "            // Keep",
        ).replace(
            "stockChrome()",
            "pane.topPadding + pane.bottomPadding + pane.titleBlockHeight + Theme.stack.titleSpace"
            " + tabs.implicitHeight + hintRoom + 2 * Theme.stack.group + 2 * stickyGap + pane.footerHeight",
        )
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_replaces_only_the_named_call_argument(self):
        name = "keyhints-unfiltered"
        copy = self.sandbox / f"tree-{name}"
        target = copy / "shell/plugins/vgs.keyhints/Window.qml"
        bind_target = copy / "shell/Ui/controls/BindField.qml"
        for path in (target, bind_target):
            path.parent.mkdir(parents=True)
        bind_source = 'ShortcutField { id: input; pluginId: root.pluginId }\n'
        bind_target.write_text(bind_source, encoding="utf-8")
        source = """FocusScope {
    id: root
    readonly property var fallback: plugins.filter(p => p.visible)
    readonly property var groups: {
        // plugins.filter(p => p.stale)
        const label = "plugins.filter(p => p.enabled)";
        const fallback = cache . plugins.filter(p => p.visible);
        return plugins /* receiver */ .
            filter(
                /* before */ (p) => p.enabled && check("),", { enabled: true })
                /* after */,
            ).map(p => p.id).filter(id => id !== "");
    }
    Section { id: group; rowSpacing: Theme.stack.group }
}
"""
        cases = (
            (source.replace("/* receiver */", ".stale"), "matches=0"),
            (source.replace("const label", "plugins.filter(p => p.stale); const label"), "matches=2"),
            (source.replace("/* after */,", "/* after */, fallback,"), "expected-one-argument"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(f"locator=FocusScope#root.groups.call-plugins.filter {evidence}", self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)
                self.assertEqual(bind_target.read_text(encoding="utf-8"), bind_source)

        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace('(p) => p.enabled && check("),", { enabled: true })', "p => true")
        expected = expected.replace("rowSpacing: Theme.stack.group", "rowSpacing: Theme.stack.row")
        self.assertEqual(target.read_bytes(), expected.replace("\n", "\r\n").encode())
        self.assertEqual(bind_target.read_text(encoding="utf-8"), bind_source.replace("root.pluginId", '""'))

    def test_replaces_indexed_call_argument_with_trailing_comma(self):
        name = "devtools-launcher-visibility"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.devtools/Service.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    id: root
    function other() { ViewLogic.launcherRows(null, false, null); }
    function publish() {
        // ViewLogic.launcherRows(null, false, null);
        const label = "ViewLogic.launcherRows(null, false, null)";
        const fallback = cache . ViewLogic.launcherRows(null, false, null);
        values.launcherRows = ViewLogic /* namespace */ .
            launcherRows(
                select({ keys: ["a", "),"] }, fallback),
                /* before */ originalVisibility() /* after */,
                values.catalog,
            );
    }
}
"""
        no_second_argument = """Item {
    id: root
    function publish() { ViewLogic.launcherRows(null, /* trailing */); }
}
"""
        cases = (
            (source.replace("/* namespace */", ".stale"), "matches=0"),
            (source.replace("const label", "ViewLogic.launcherRows(null, false); const label"), "matches=2"),
            (no_second_argument, "argument-index=1 arguments=1"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("originalVisibility()", "true")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)
        self.assertIn("unchanged", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_replaces_indexed_call_argument_at_closing_parenthesis(self):
        name = "scratchpads-plain-notice"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.scratchpads/Service.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    id: root
    function answered(name, answer) {
        if (answer === "no-pad") {
            notice(noticeTitle({ name: name, flags: [1, 2] }, "cannot open"),
                /* before */ ARGUMENT /* after */);
        }
    }
}
"""
        expected = source.replace(
            "ARGUMENT",
            '"Another pad uses the window class " + pad["class"] + ". Give each pad its own window class in Plugins."',
        )
        for argument in (
            'message(\n                    pad["class"], "[Plugins](page:vgs.scratchpads/Settings)"\n                )',
            '""',
            'reason === "already-open" ? "note" : "try later"',
        ):
            with self.subTest(argument=argument):
                target.write_text(source.replace("ARGUMENT", argument), encoding="utf-8")
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_renames_one_direct_function_in_scoped_object(self):
        name = "devtools-summon-focus"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.devtools/Window.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    Item {
        id: other
        Connections { function onSummoned() { unaffected(); } }
    }
    Item {
        id: toolRow
        Connections {
            // function onSummoned() { decoy(); }
            property string label: "function onSummoned() { decoy(); }"
            function other() { function onSummoned() { decoy(); } }
            function /* before */
                onSummoned /* after */
                ()
            {
                toolRow.focusIfTarget();
            }
        }
    }
}
"""
        cases = (
            (source.replace("onSummoned /* after */", "onDifferent /* after */"), "matches=0"),
            (source.replace("function /* before */", "function onSummoned() {}\n            function /* before */"),
             "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("onSummoned /* after */", "onTargetRowChanged /* after */")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_replaces_nested_initializer_in_loop(self):
        name = "placement-slide-control"
        target = self.sandbox / f"tree-{name}/shell/Core/Plugins.qml"
        target.parent.mkdir(parents=True)
        source = """Singleton {
    function barDragSectionGeometry(hostKey, section) {
        const callback = () => { const x = unrelated(); return x; };
        const label = "const x = unrelated();";
        for (const entry of entries) {
            // const x = unrelated();
            const /* before-name */ x = /* before-value */ settled.x +
                restX(placed.slice(0, placed.indexOf(entry.widget)), container.spacing) /* after */;
            widgets.push({ x: x });
        }
    }
}
"""
        cases = (
            (source.replace("/* before-name */ x", "/* before-name */ y"), "matches=0"),
            (source.replace("widgets.push({ x: x });", "const x = duplicate();"), "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace(
            "settled.x +\n                restX(placed.slice(0, placed.indexOf(entry.widget)), container.spacing)",
            "entry.widget.mapToItem(null, 0, 0).x",
        )
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_replaces_condition_in_braced_handler_binding(self):
        name = "placement-builtin-confirm-control"
        target = self.sandbox / f"tree-{name}/shell/Ui/BarWidget.qml"
        target.parent.mkdir(parents=True)
        source = """Item {
    MenuItem {
        onHovered: { if (builtin) mark(); }
        onTriggered: /* handler */ {
            const label = "if (builtin) other();";
            if (ready) {
                // if (builtin) other();
                if (/* before */ root.frame.describe()
                    .builtin /* after */) hide();
            }
            defaultAction();
        }
    }
}
"""
        expression_handler = """Item {
    MenuItem { onTriggered: () => builtin ? hide() : defaultAction() }
}"""
        cases = (
            (expression_handler, "expected-block-binding"),
            (source.replace("onTriggered:", "onElsewhere:"), "matches=0"),
            (source.replace("defaultAction();", "if (builtin) defaultAction();"), "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        for head in ("/* handler */", "mouse =>\n           ", "(mouse, /* second */ index,) =>"):
            with self.subTest(head=head):
                handler = source.replace("/* handler */", head)
                target.write_text(handler, encoding="utf-8")
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                expected = handler.replace("root.frame.describe()\n                    .builtin", "false")
                self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_removes_direct_call_statement_from_named_function(self):
        name = "startup-migrations-original"
        target = self.sandbox / f"tree-{name}/shell/Core/Registry.qml"
        target.parent.mkdir(parents=True)
        statement = "Plugins /* receiver */ .\n            startMigrations(  );"
        source = """Singleton {
    id: root
    function other() { Plugins.startMigrations(); }
    function applyScan(text) {
        const label = "Plugins.startMigrations();";
        const result = Plugins.startMigrations();
        if (ready) { Plugins.startMigrations(); }
        /* before */ STATEMENT /* after */
        changed();
    }
}
"""
        cases = (
            (f"return {statement}", "matches=0"),
            (f"{statement} Plugins.startMigrations();", "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(source.replace("STATEMENT", broken), encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), source.replace("STATEMENT", broken))

        target.write_text(source.replace("STATEMENT", statement), encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"), source.replace("STATEMENT", ""))

    def test_inserts_once_before_direct_call_statement(self):
        name = "turned-off-on-destroy"
        target = self.sandbox / f"tree-{name}/shell/Core/Plugins.qml"
        target.parent.mkdir(parents=True)
        source = """Singleton {
    id: root
    function other(row) { row.lifetime.drain(); }
    function destroyBuilt(hostKey, instance) {
        const row = rowFor(hostKey, instance);
        if (onScreen) instance.visible = false;
        // if (typeof instance.turnedOff === "function") instance.turnedOff();
        row.lifetime.drain();
        forget(hostKey, instance);
    }
}
"""
        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("        row.lifetime.drain();", (
            '        if (typeof instance.turnedOff === "function") instance.turnedOff();\n'
            "        row.lifetime.drain();"
        ))
        expected_bytes = expected.replace("\n", "\r\n").encode()
        self.assertEqual(target.read_bytes(), expected_bytes)
        self.assertIn("unchanged", self.refused(name=name))
        self.assertEqual(target.read_bytes(), expected_bytes)

    def test_inserts_height_trace_before_the_cache_guard(self):
        name = "notifications-panel-height"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.notifications/Panel.qml"
        target.parent.mkdir(parents=True)
        source = """FocusScope {
    id: root
    function actualRowHeight(key, height) {
        const cached = measuredRows[key];
        if (cached === undefined) return;
        // Keep this read before updating the cache.
        GUARD
        cached.height = height;
    }
}"""
        guard = "if (cached /* previous */ . height === height) return;"
        nested = source.replace("GUARD", f"callback(() => {{ {guard} }});")
        target.write_text(nested, encoding="utf-8")
        self.assertIn("expected-direct-if", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), nested)

        target.write_text(source.replace("GUARD", guard), encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        trace = (
            'console.log("notification-height-trace:" + JSON.stringify({ key: key, summary: rows[indexOfKey(key)].summary,'
            ' old: cached.height, height: height }));'
        )
        expected = source.replace("GUARD", f"{trace}\n        {guard}")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)
        self.assertIn("unchanged", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_rewrites_standalone_assignments_in_function_and_nested_handler(self):
        name = "settings-page-navigation"
        plugin = self.sandbox / f"tree-{name}/shell/plugins/vgs.settings"
        plugin.mkdir(parents=True)
        target = plugin / "PluginPage.qml"
        window = plugin / "Window.qml"
        window_source = """FocusScope {
    function openPage(id) {
        const reply = openPlugin(id);
        return reply;
    }
}
"""
        source = """FocusScope {
    id: page
    Keys.forwardTo: [tabs]
    function elsewhere() { tabs.currentIndex = other(); }
    function open() {
        const label = "tabs.currentIndex = other();";
        const result = (tabs.currentIndex = other());
        tabs /* receiver */ .
            currentIndex = /* before */ compute({ items: [0, 1] }) /* after */;
    }
    TabPages {
        id: tabs
        onCurrentIndexChanged: /* handler */ {
            const callback = () => { layout.scrollArea.contentY = ignored(); };
            if (ready) {
                /* leading */ layout . scrollArea .
                    contentY = read({ y: 0 }); /* trailing */
                return;
            }
        }
    }
}
"""
        window.write_text(window_source, encoding="utf-8")
        cases = (
            (source.replace("currentIndex = /* before */", "currentIndex === /* before */"), "matches=0"),
            (source.replace("return;", "layout.scrollArea.contentY = again();"), "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)
                self.assertEqual(window.read_text(encoding="utf-8"), window_source)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("compute({ items: [0, 1] })", "1").replace(
            "layout . scrollArea .\n                    contentY = read({ y: 0 });", "",
        ).replace("    Keys.forwardTo: [tabs]\n", "")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)
        self.assertEqual(window.read_text(encoding="utf-8"), window_source.replace("openPlugin(id)", '"ok"'))

    def test_replaces_one_decoded_element_in_returned_literal_array(self):
        name = "kp-escape"
        target = self.sandbox / f"tree-{name}/shell/Core/HyprlandLayer.js"
        target.parent.mkdir(parents=True)
        source = r'''function keyPassthroughLines() {
    const callback = () => { return ["        hl.bind(\""]; };
    return /* ordered Lua lines */ [
        callback(),
        () => ["        hl.bind(\""],
        '"        hl.bind(\\""',
        // "        hl.bind(\"",
        /* before */ TARGET /* after */,
        "end"
    ];
}
'''
        original = r'''"        hl.\u0062ind(\"" +
            p.cancel + "\", hl.dsp.submap(\"reset\"), { description = \"" + p.description + "\" })"'''
        replacement = r'''"        hl.bind(\"" + p.cancel + "\", hl.dsp.exec_cmd(\"true\"), { description = \"" + p.description + "\" })"'''
        cases = (
            (source.replace("TARGET", '"other"'), "matches=0"),
            (source.replace("TARGET", f"{original}, {original}"), "matches=2"),
            (source.replace("return /* ordered Lua lines */ [", "return\n    [").replace("TARGET", original),
             "expected-returned-array"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source.replace("TARGET", original), encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("TARGET", replacement)
        self.assertEqual(target.read_text(encoding="utf-8"), expected)
        self.assertIn("unchanged", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_removes_one_terminal_element_in_concat_array(self):
        name = "scratchpads-gaps"
        target = self.sandbox / f"tree-{name}/shell/Core/HyprlandLayer.js"
        target.parent.mkdir(parents=True)
        source = """function padLines(section, motion) {
    const lines = [TARGET];
    return lines /* receiver */ .
        concat(
            [
                "first"SEPARATOR
                /* before */ LAST /* after */
            ] /* array */
        );
}
"""
        literal = json.dumps(
            "        hl.workspace_rule({ workspace = pads.prefix .. name, gaps_in = 0, gaps_out = { top = top, "
            "right = width - w - left, bottom = height - h - top, left = left } })"
        )
        source = source.replace("TARGET", literal)
        stock = source.replace("SEPARATOR", ",").replace("LAST", literal)
        broken = stock.replace("] /* array */", '] /* array */, "extra"')
        target.write_text(broken, encoding="utf-8")
        self.assertIn("expected-returned-array", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), broken)

        for trailing in ("", ","):
            with self.subTest(trailing=trailing):
                target.write_text(stock.replace(" /* after */", trailing + " /* after */"), encoding="utf-8")
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                expected = source.replace("SEPARATOR", trailing).replace("LAST", "")
                self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_adds_one_module_import_after_header_anchor(self):
        name = "keyboard-direct-hyprctl"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.keyboard/Widget.qml"
        target.parent.mkdir(parents=True)
        source = """// import QtQuick
/* import Quickshell */
  import /* module */ QtQuick 2.15 as Quick; /* attached
     comment */
import qs.Ui
BarWidget {
    property string text: "import Quickshell"
    function switchNext() {
        const reply = shell.dispatch();
        return reply;
    }
}
"""
        cases = (
            (source.replace("/* module */ QtQuick", "/* module */ QtOther"), "matches=0"),
            (source.replace("import qs.Ui", "import QtQuick\nimport qs.Ui"), "matches=2"),
            (source.replace("import qs.Ui", "import Quickshell as Other\nimport qs.Ui"), "already-present"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("import qs.Ui", "  import Quickshell\nimport qs.Ui").replace(
            "shell.dispatch()", '(Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", "next"]), "ok")',
        )
        self.assertEqual(target.read_bytes(), expected.replace("\n", "\r\n").encode())

    def test_retargets_the_aliased_relative_import_and_inserts_typed_members(self):
        name = "settings-tui-install-observe"
        target = self.sandbox / f"tree-{name}/shell/Core/TuiRunner.qml"
        target.parent.mkdir(parents=True)
        source = """// import "unrelated.js" as Logic
import qs.Commons
import /* keep */ 'PluginLogic.js' as Logic
import 'Elsewhere.js' as Other
Scope {
    id: root // runner
    property var inert: null
}
"""
        duplicate = source.replace("Scope {", "import 'Duplicate.js' as Logic\nScope {")
        target.write_text(duplicate, encoding="utf-8")
        self.assertIn("locator=import-as-Logic matches=2", self.refused(name=name))
        self.assertEqual(target.read_text(encoding="utf-8"), duplicate)

        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("import qs.Commons\n", "import qs.Commons\nimport qs.Core\n").replace(
            "'PluginLogic.js' as Logic", "'../PluginLogic.js' as Logic",
        ).replace(
            "    id: root // runner\n",
            '    id: root // runner\n'
            '    property string smokeAnswer: ""\n'
            '    property var smokeMissing: []\n'
            '    function smokeRun() {\n'
            '        smokeMissing = Notices.missingOf("acme.status");\n'
            '        smokeAnswer = runFor("acme.status", "setup");\n'
            '    }\n',
        )
        self.assertEqual(target.read_bytes(), expected.replace("\n", "\r\n").encode())

    def test_replaces_only_the_named_call_expression_inside_the_access_filter(self):
        name = "displays-pane-ready-drawn"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.displays/Pane.qml"
        target.parent.mkdir(parents=True)
        source = """FocusScope {
    id: root
    property var shell: null
    focus: true
    readonly property var accessRows: rows.filter(r => r.visible && CALL).map(r => r.value)
    readonly property var otherRows: rows.filter(r => Logic.accessNeeded(r.value))
}"""
        call = "Logic /* judge */ . accessNeeded(\n        r.value\n    )"
        target.write_text(source.replace("CALL", call), encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("CALL", "true").replace(
            "shell: null", "shell: parent.shell",
        ).replace("focus: true", "focus: false")
        self.assertEqual(target.read_text(encoding="utf-8"), expected)

    def test_retypes_only_the_owned_popup_tracker(self):
        name = "summon-popup-no-commit"
        tree = self.sandbox / f"tree-{name}/shell"
        popup = tree / "Hosts/SummonPopup.qml"
        tracker = tree / "Commons/AnchorTracker.qml"
        popup.parent.mkdir(parents=True)
        tracker.parent.mkdir()
        popup_source = """import qs.Core
PopupWindow {
    id: popup
    property real motionProgress: 0
    readonly property AnchorTracker /* shared type */ tracker: AnchorTracker { popup: popup }
    Item { readonly property AnchorTracker tracker: AnchorTracker { popup: popup } }
}
"""
        tracker_source = """QtObject {
    id: tracker
    property bool closeOnHide: true
    function requestFrame() { if (window !== null) window.update(); }
}
"""
        popup.write_text(popup_source, encoding="utf-8")
        tracker.write_text(tracker_source, encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        popup_text = popup.read_text(encoding="utf-8")
        self.assertIn(
            "readonly property AnchorTrackerNoCommit /* shared type */ tracker: AnchorTrackerNoCommit { popup: popup }",
            popup_text,
        )
        self.assertIn("Item { readonly property AnchorTracker tracker: AnchorTracker { popup: popup } }", popup_text)
        self.assertIn("tracker.skipCommit = true;", popup_text)
        self.assertIn("if (!skipCommit && window !== null) window.update();", tracker.read_text(encoding="utf-8"))

    def test_adds_the_overlay_signal_only_to_the_named_scope(self):
        name = "overlays-select-no-catch"
        tree = self.sandbox / f"tree-{name}/shell/Ui"
        dismiss = tree / "overlay/DismissScope.qml"
        select = tree / "controls/Select.qml"
        dismiss.parent.mkdir(parents=True)
        select.parent.mkdir()
        dismiss_source = """FocusScope {
    id: scope
    focus: true
    Item { signal smokePressed() }
    Component {
        id: catcherComponent
        MouseArea { onPressed: close() }
    }
}"""
        select_source = """T.AbstractButton {
    id: root
    property string emptyText: ""
    PopupWindow {
        id: list
        DismissScope {
            anchor: root
            ListCursor { id: plate }
        }
    }
}"""
        duplicate = dismiss_source.replace("    focus: true", "    focus: true\n    signal smokePressed()")
        select.write_text(select_source, encoding="utf-8")
        dismiss.write_text(duplicate, encoding="utf-8")
        self.assertIn("smokePressed already-present", self.refused(name=name))
        self.assertEqual(dismiss.read_text(encoding="utf-8"), duplicate)
        self.assertEqual(select.read_text(encoding="utf-8"), select_source)

        dismiss.write_text(dismiss_source, encoding="utf-8")
        reply = self.invoke(name=name)

        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = duplicate.replace("onPressed: close()", "onPressed: { scope.smokePressed(); }")
        self.assertEqual(dismiss.read_text(encoding="utf-8"), expected)
        self.assertIn("onSmokePressed: root.smokeMarks += 1", select.read_text(encoding="utf-8"))

    def test_selects_qml_object_by_one_direct_typed_method(self):
        name = "skip-running"
        target = self.sandbox / f"tree-{name}/shell/SmokeProduct.qml"
        target.parent.mkdir(parents=True)
        runner = self.sandbox / f"tree-{name}/bin/vgshell"
        runner.parent.mkdir()
        start = r'''help_text() {
    case "$cmd" in
        start) : ;;
        run) : ;;
    esac
}
case "${cmd}" in
    start )
        # if pid="$(shell_pid 2>/dev/null)"; then
        if \
            pid="$(
                shell_pid \
                    2>/dev/null
            )"; then
            :
        fi
    ;;
    run )
        if pid="$(shell_pid 2>/dev/null)"; then :; fi
    ;;
esac
'''
        runner.write_text(start, encoding="utf-8")
        source = """ShellRoot {
    id: root
    IpcHandler {
        // function version(): string { return "comment"; }
        property string label: "function version(): string { return false; }"
        property var callback:
            function version() { return "expression"; }
        function other() { function version() { return "nested"; } }
    }
    IpcHandler {
        function /* before */
            version() /* type */ :
            string { return root.startedVersion; }
    }
}
"""
        cases = (
            (source.replace("version() /* type */", "revision() /* type */"), "matches=0"),
            (source.replace("property var callback:", 'function version(): string { return "other"; }\n'
                            "        property var callback:"), "matches=2"),
            (source.replace("function /* before */", "function version() {}\n        function /* before */"),
             "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(broken=broken):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("return root.startedVersion;", 'return "0.0.0";')
        self.assertEqual(target.read_text(encoding="utf-8"), expected)
        self.assertEqual(runner.read_text(encoding="utf-8"), start.replace('            pid="', '            false && pid="'))

    def test_inherited_lock_changes_only_the_owned_shell_launch_group(self):
        name = "inherited"
        runner = self.sandbox / f"tree-{name}/bin/vgshell"
        runner.parent.mkdir(parents=True)
        source = r'''other() { exec 9>&-; }
shell_launch() {
    export VGSHELL_VERSION="$loaded" # an example of ) & in a comment
    ( printf '%s\n' "${BASHPID}" >&9
      # Closing this descriptor prevents the shell from passing it on.
      exec \
          9>&-
      export VGSHELL_STARTED_AT="$(date +%s%3N)"
      VGSHELL_RUNNER_PID=$BASHPID exec setpriv \
          --pdeathsig TERM -- qs -p "$shell_dir"
    ) &
    shell_child=$!
}
'''
        variants = (
            (source.replace('    ) &', '    )'), 'changed-launch-group'),
            (source.replace('          9>&-', '          8>&-'), 'matches=0'),
            (source.replace('    shell_child=$!', '    shell_child=$!\n    shell_child=$!'), 'matches=2'),
        )
        for invalid, evidence in variants:
            with self.subTest(evidence=evidence):
                runner.write_text(invalid, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(runner.read_text(encoding="utf-8"), invalid)

        runner.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = (source.replace("    ( printf", "     printf")
                    .replace("      exec \\\n          9>&-", "      :")
                    .replace("    ) &\n", "    \n \n"))
        self.assertEqual(runner.read_text(encoding="utf-8"), expected)

    def test_inserts_child_before_unique_direct_declaration(self):
        name = "theme-browser-rail-band"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.themes/ThemeView.qml"
        target.parent.mkdir(parents=True)
        source = """Pane {
    id: layout
    Item {
        property var nested: [BrowserEmptyState {}]
        property Component other:
            BrowserEmptyState {}
        CardCarousel {}
        // Keep this comment with the empty state.
        /* Empty state is the anchor.
           It keeps its reflow. */ BrowserEmptyState /* anchor */
        {
            text: "BrowserEmptyState {}"
        }
    }
}
"""
        cases = (
            (source.replace("BrowserEmptyState /* anchor */", "OtherState /* anchor */"), "matches=0"),
            (source.replace("CardCarousel {}", "BrowserEmptyState {}"), "matches=2"),
        )
        for broken, evidence in cases:
            with self.subTest(evidence=evidence):
                target.write_text(broken, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), broken)

        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("        // Keep this comment", (
            "        MouseArea { anchors.fill: parent }\n"
            "        // Keep this comment"
        ))
        self.assertEqual(target.read_text(encoding="utf-8"), expected)
        self.assertIn("already-present", self.refused(name=name))

    def test_inserts_first_declared_child_after_named_parents_id(self):
        name = "theme-browser-resting-text"
        target = self.sandbox / f"tree-{name}/shell/plugins/vgs.themes/ThemeView.qml"
        target.parent.mkdir(parents=True)
        source = """Pane {
    footer: [
        Column { id: other; CardName {} },
        Column {
            id: caption; /* id comment
                continues */
            width: parent.width
            CardName {}
            BrowserSlot {}
        }
    ]
}
"""
        target.write_bytes(source.replace("\n", "\r\n").encode())
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        expected = source.replace("            width:", '            Label { role: "hint"; text: "Enter" }\n            width:')
        self.assertEqual(target.read_bytes(), expected.replace("\n", "\r\n").encode())

    def test_refuses_ambiguous_missing_and_unchanged(self):
        cases = (
            (b"Item {}\n" + STOCK, "locator=root matches=2"),
            (STOCK.replace(b"    function", b"    function choose() {}\n    function"), "locator=Item.choose matches=2"),
            (STOCK.replace(b"        return", b"        const handed = true;\n        return"), "const-handed matches=2"),
            (STOCK.replace(b"function choose", b"function other"), "locator=Item.choose matches=0"),
            (STOCK.replace(b"const handed", b"const ignored"), "const-handed matches=0"),
            (STOCK.replace(b"answer.screen && handOff(answer.id)", b"false"), "const-handed unchanged"),
            (STOCK.replace(b"handOff(answer.id);", b"handOff(answer.id)"), "unsupported-line-break"),
            (STOCK.replace(b"handOff(answer.id);", b"handOff(answer.id), other = true;"), "expected-single-semicolon"),
        )
        for source, evidence in cases:
            with self.subTest(evidence=evidence):
                self.target.write_bytes(source)
                self.assertIn(evidence, self.refused())
                self.assertEqual(self.target.read_bytes(), source)

    def test_python_control_uses_its_named_scope_and_utf8_offsets(self):
        name = "idle-inhibit-replace"
        target = self.sandbox / f"tree-{name}/bin/vgshell-idle-inhibit"
        target.parent.mkdir(parents=True)
        source = """def other():
    return wire.pack_body("su", [NAME, DO_NOT_QUEUE])

def main():
    return ("clé", wire.pack_body(
        # The formatting of this call is independent of the control.
        'su', [NAME, DO_NOT_QUEUE],
    ))  # keep this source comment
"""
        target.write_text(source, encoding="utf-8")
        reply = self.invoke(name=name)
        self.assertEqual(reply.returncode, 0, reply.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"), """def other():
    return wire.pack_body("su", [NAME, DO_NOT_QUEUE])

def main():
    return ("clé", (wire.pack_body("su", [NAME, DO_NOT_QUEUE | 2])))  # keep this source comment
""")

    def test_python_control_refuses_unreadable_missing_and_ambiguous_targets(self):
        name = "idle-inhibit-replace"
        target = self.sandbox / f"tree-{name}/bin/vgshell-idle-inhibit"
        target.parent.mkdir(parents=True)
        expression = 'wire.pack_body("su", [NAME, DO_NOT_QUEUE])'
        for source, evidence in (
            ("def main():\n    return (\n", "syntax line="),
            ("def main():\n    return 0\n", "matches=0"),
            (f"def main():\n    return {expression}, {expression}\n", "matches=2"),
        ):
            with self.subTest(evidence=evidence):
                target.write_text(source, encoding="utf-8")
                self.assertIn(evidence, self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), source)

    def test_capture_worker_controls_match_expected_count_and_named_assignment(self):
        cases = (
            ("focus", """class Capture:
    def selection(self):
        emit(
            'selection-ended',  # before yielding
        )
        emit("selection-ended")

    def unrelated(self):
        emit("selection-ended")
""", """class Capture:
    def selection(self):
        (None)
        (None)

    def unrelated(self):
        emit("selection-ended")
"""),
            ("window", """class Capture:
    def targets(self):
        boxes = (  # the choice's input
            windows
        )
        return boxes, windows
""", """class Capture:
    def targets(self):
        boxes = (  # the choice's input
            (outputs)
        )
        return boxes, windows
"""),
        )
        for variant, source, changed in cases:
            with self.subTest(variant=variant):
                name = f"capture-worker-{variant}"
                target = self.sandbox / f"tree-{name}/shell/plugins/vgs.capture/helper/capture.py"
                target.parent.mkdir(parents=True)
                target.write_text(source, encoding="utf-8")
                reply = self.invoke(name=name)
                self.assertEqual(reply.returncode, 0, reply.stderr)
                self.assertEqual(target.read_text(encoding="utf-8"), changed)

                extra = '        emit("selection-ended")\n' if variant == "focus" else "        boxes = windows\n"
                insertion = source.index("\n", source.index("    def ")) + 1
                ambiguous = source[:insertion] + extra + source[insertion:]
                target.write_text(ambiguous, encoding="utf-8")
                self.assertIn("matches=3" if variant == "focus" else "matches=2", self.refused(name=name))
                self.assertEqual(target.read_text(encoding="utf-8"), ambiguous)

    def test_vpn_scanner_rewrites_only_the_owned_named_assignment(self):
        target = self.sandbox / "repo/bin/vgshell-scan"
        target.parent.mkdir()
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        original = """UNRELATED = ("/usr/lib/NetworkManager/VPN", "/etc/NetworkManager/VPN")
NM_VPN_DIRECTORIES = (
    "/usr/lib/NetworkManager/VPN",  # installed paths
    '/etc/NetworkManager/VPN',
)  # config boundary
"""
        for fixture_name in ("vpn-plugins", "vpn-shot-plugins"):
            with self.subTest(fixture=fixture_name):
                fixture = self.sandbox / fixture_name
                (fixture / "lib").mkdir(parents=True)
                (fixture / "etc").mkdir()
                target.write_text(original, encoding="utf-8")
                target.chmod(0o755)
                result = self.scripted(env, "--vpn-scanner-directories", self.sandbox, fixture_name)
                self.assertEqual(result.returncode, 0, result.stderr)
                changed = target.read_text(encoding="utf-8")
                self.assertIn(original.splitlines()[0], changed)
                self.assertIn(repr((str(fixture / "lib"), str(fixture / "etc"))), changed)
                self.assertIn("# config boundary", changed)
                self.assertEqual(target.stat().st_mode & 0o777, 0o755)

                result = self.scripted(env, "--vpn-scanner-directories", self.sandbox, fixture_name)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("unchanged", result.stderr)
                self.assertEqual(target.read_text(encoding="utf-8"), changed)

                target.write_text(original, encoding="utf-8")
                (fixture / "etc").rmdir()
                (fixture / "etc").symlink_to(self.world, target_is_directory=True)
                result = self.scripted(env, "--vpn-scanner-directories", self.sandbox, fixture_name)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("unsafe-path=vpn-scanner-fixture", result.stderr)
                self.assertEqual(target.read_text(encoding="utf-8"), original)

    def test_updates_package_log_binding_is_owned_and_accepts_reflow(self):
        home = self.sandbox / "home"
        package_log = home / ".local/state/vgshell/updates-smoke/pacman.log"
        package_log.parent.mkdir(parents=True)
        package_log.touch()
        relative = "shell/plugins/vgs.updates/Service.qml"
        stock = self.sandbox / "repo" / relative
        target = home / ".config/vgshell/plugins/vgs.updates/Service.qml"
        source = """Item {
    id: root
    // The package log is read by two different file watchers.
    readonly property string packageLogPath:
        '/var/log/pacman.log'
    Item {
        property string packageLogPath: "/unrelated"
    }
}
"""
        for path in (stock, target):
            path.parent.mkdir(parents=True)
            path.write_text(source, encoding="utf-8")
        env = {"VGSHELL_WORLD_ROOT": str(self.world)}
        args = ("--updates-control", "package-log", self.sandbox)
        result = self.scripted(env, *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"),
                         source.replace("'/var/log/pacman.log'", json.dumps(str(package_log))))
        self.assertEqual(stock.read_text(encoding="utf-8"), source)

        target.write_text(source, encoding="utf-8")
        package_log.unlink()
        package_log.symlink_to(stock)
        result = self.scripted(env, *args)
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertIn("unsafe-path=updates-package-log", result.stderr)
        self.assertEqual(target.read_text(encoding="utf-8"), source)

    def test_refuses_sandbox_outside_world_tmp(self):
        outside = self.world / "elsewhere" / self.sandbox.name
        path = outside / f"tree-{NAME}" / RELATIVE
        path.parent.mkdir(parents=True)
        path.write_bytes(STOCK)
        self.assertIn("sandbox-outside-world-tmp", self.refused(sandbox=outside))
        self.assertEqual(path.read_bytes(), STOCK)

    def test_refuses_symlink_parent(self):
        parent = self.target.parent
        original = parent.with_name("original")
        parent.rename(original)
        parent.symlink_to(original, target_is_directory=True)
        self.refused()
        self.assertEqual((original / self.target.name).read_bytes(), STOCK)

    def test_refuses_symlink_world_ancestor(self):
        ancestor = self.world.parent
        link = ancestor / "alias"
        link.symlink_to(ancestor, target_is_directory=True)
        self.refused(world=link / self.world.name, sandbox=link / self.sandbox.relative_to(ancestor))
        self.assertEqual(self.target.read_bytes(), STOCK)

    def test_refuses_linked_or_special_source(self):
        for kind in ("symlink", "hardlink", "fifo"):
            with self.subTest(kind=kind):
                self.target.unlink()
                if kind == "symlink":
                    self.target.symlink_to(self.stock)
                elif kind == "hardlink":
                    os.link(self.stock, self.target)
                else:
                    os.mkfifo(self.target)
                self.assertIn("file-type-owner-or-links", self.refused())


if __name__ == "__main__":
    unittest.main()
