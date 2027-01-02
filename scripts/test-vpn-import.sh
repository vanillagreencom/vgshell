#!/usr/bin/env bash
# The shipped VPN import script with private fake gum, nmcli and the core's
# requirement reader. Scanner tests own the .name file layouts. Each TUI
# run gets only the fake tools and node on PATH, and no display variables.
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
python3 - "$repo" <<'PY'
import json, os, pathlib, shutil, subprocess, sys, tempfile
repo = pathlib.Path(sys.argv[1])
script = repo / 'shell/plugins/vgs.vpn/tui/import.sh'
with tempfile.TemporaryDirectory(prefix='vpn-import-') as directory:
    root = pathlib.Path(directory)
    tools = root / 'tools'
    tools.mkdir()
    (tools / 'bash').symlink_to(shutil.which('bash'))
    node = subprocess.check_output([shutil.which('node'), '-p', 'process.execPath'],
                                   env={'PATH': os.environ.get('PATH', '')}, text=True).strip()
    (tools / 'node').symlink_to(node)
    lib = root / 'bin/lib'
    lib.mkdir(parents=True)
    (lib / 'tui.sh').symlink_to(repo / 'bin/lib/tui.sh')
    fake = '#!' + sys.executable + '\n' + '''import json, os, pathlib, sys
root = pathlib.Path(os.environ['FAKE_ROOT'])
config = json.loads((root / 'config.json').read_text())
name = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
with (root / 'calls.jsonl').open('a') as log:
    log.write(json.dumps([name, args]) + '\\n')
if name == 'vgshell':
    assert args == ['plugin', 'requirements', '--json', 'vgs.vpn']
    state = config['plugin']
    if state == 'unreadable':
        print(config['private'], file=sys.stderr)
        sys.exit(1)
    if state == 'malformed':
        print('{')
    else:
        print(json.dumps([] if state == 'undeclared' else [{
            'name': 'org.freedesktop.NetworkManager.openvpn', 'state': state
        }]))
elif name == 'gum':
    if args[0] == 'file':
        print(config['path'])
        sys.exit(config['picker'])
    if config['header_failed']:
        print(config['private'], file=sys.stderr)
        sys.exit(1)
    print(args[-1])
else:
    print(config['reply'])
    if config['diagnostic']:
        print(config['private'], file=sys.stderr)
    sys.exit(config['exit'])
'''
    for name in ('gum', 'nmcli'):
        (tools / name).write_text(fake)
        (tools / name).chmod(0o755)
    (root / 'bin/vgshell').write_text(fake)
    (root / 'bin/vgshell').chmod(0o755)
    private = root / 'private key files'
    conf = str(private / 'Home tunnel.conf')
    ovpn = str(private / 'Office VPN.ovpn')
    secret = 'PrivateKey = PRIVATE-FIXTURE-NEVER-SHOW'
    added = "Connection '{}' (aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee) successfully added."
    # name, picker status, picked path, core plugin state, nmcli status,
    # nmcli reply, nmcli import type or None, exit status. An installed
    # plugin is idle: nothing answers on any bus.
    rows = [
        ('cancel', 1, conf, 'missing', 0, '', None, 0),
        ('interrupt', 130, conf, 'missing', 0, '', None, 0),
        ('empty', 0, '', 'missing', 0, '', None, 0),
        ('picker-failure', 2, conf, 'missing', 0, '', None, 2),
        ('header-failure', 0, conf, 'missing', 0, '', None, 69),
        ('bad-arguments', 0, conf, 'missing', 0, '', None, 2),
        ('wireguard', 0, conf, 'missing', 0, added.format('Home tunnel'), 'wireguard', 0),
        ('wireguard-refusal', 0, conf, 'missing', 10, conf + '\n' + secret, 'wireguard', 10),
        ('path-as-name', 0, conf, 'missing', 0, added.format(conf), 'wireguard', 0),
        ('secret-as-name', 0, conf, 'missing', 0, added.format(secret), 'wireguard', 0),
        ('unusual-success', 0, conf, 'missing', 0, secret, 'wireguard', 0),
        ('diagnostic-success', 0, conf, 'missing', 0, '', 'wireguard', 0),
        ('openvpn-installed', 0, ovpn, 'present', 0, added.format('Office VPN'), 'openvpn', 0),
        ('openvpn-refusal', 0, ovpn, 'present', 1, "Error: failed to import '" + ovpn + "': " + secret, 'openvpn', 1),
        ('invalid-request', 0, conf, 'missing', 2, secret, 'wireguard', 2),
        ('timeout', 0, conf, 'missing', 3, secret, 'wireguard', 3),
        ('not-running', 0, conf, 'missing', 8, secret, 'wireguard', 8),
        ('openvpn-plugin-absent', 0, ovpn, 'missing', 0, '', None, 69),
        ('core-read-failed', 0, ovpn, 'unreadable', 0, '', None, 69),
        ('core-read-malformed', 0, ovpn, 'malformed', 0, '', None, 69),
        ('core-requirement-undeclared', 0, ovpn, 'undeclared', 0, '', None, 69),
        ('other-extension', 0, str(private / 'Office VPN.txt'), 'present', 0, '', None, 69),
        ('upper-case-conf', 0, str(private / 'Home tunnel.CONF'), 'present', 0, '', None, 69),
        ('extension-on-directory', 0, str(private / 'tunnels.conf' / 'home'), 'present', 0, '', None, 69),
    ]
    def suite(target):
        outputs = {}
        for name, picker, selected, plugin, code, reply, kind, status in rows:
            (root / 'config.json').write_text(json.dumps({'picker': picker, 'path': selected,
                'exit': code, 'reply': reply, 'plugin': plugin, 'private': secret,
                'header_failed': name == 'header-failure',
                'diagnostic': name in ('diagnostic-success', 'wireguard-refusal')}))
            (root / 'calls.jsonl').write_text('')
            args = [str(tools / 'bash'), str(target)]
            if name == 'bad-arguments':
                args.append('unexpected')
            result = subprocess.run(args, env={
                'PATH': str(tools), 'HOME': str(root), 'VGS_TUI_LIB': str(lib / 'tui.sh'),
                'FAKE_ROOT': str(root), 'LC_ALL': 'C', 'VGS_TEST_RUN': '1'
            }, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=10)
            calls = [json.loads(line) for line in (root / 'calls.jsonl').read_text().splitlines()]
            imports = [argv for tool, argv in calls if tool == 'nmcli']
            expected = [] if kind is None else [['connection', 'import', 'type', kind, 'file', selected]]
            assert imports == expected, (name, 'wrong import call')
            if name in ('header-failure', 'bad-arguments'):
                assert not any(tool == 'gum' and argv[0] == 'file' for tool, argv in calls), (name, 'picker started')
            assert result.returncode == status, (name, result.returncode)
            output = result.stdout + result.stderr
            assert not any(value in output for value in (str(private), 'PRIVATE-FIXTURE-NEVER-SHOW',
                'Home tunnel', 'Office VPN', 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee')), (name, 'private output')
            outputs[name] = output.strip()
        for name in ('path-as-name', 'secret-as-name', 'unusual-success', 'diagnostic-success', 'openvpn-installed'):
            assert outputs[name] == outputs['wireguard'], (name, 'success depends on tool output')
        assert outputs['wireguard'] != outputs['cancel'], 'missing import result'
        for name in ('timeout', 'not-running', 'invalid-request'):
            assert outputs[name] != outputs['openvpn-refusal'], (name, 'known cause lost')
        # The two refusals tell the user different things.
        assert outputs['openvpn-plugin-absent'] and outputs['other-extension'], 'empty refusal'
        assert outputs['openvpn-plugin-absent'] != outputs['other-extension'], 'one refusal for two causes'
    suite(script)
    source = script.read_text()
    controls = [
        ('unquoted-path', 'file "$file" >/dev/null', 'file $file >/dev/null'),
        ('private-success-output', 'file "$file" >/dev/null 2>&1', 'file "$file" 2>/dev/null'),
        ('private-diagnostic-output', 'file "$file" >/dev/null 2>&1', 'file "$file" >/dev/null'),
        ('private-core-output', 'requirements --json vgs.vpn 2>/dev/null', 'requirements --json vgs.vpn'),
        ('missing-success', 'vgs_tui_success "VPN imported. Open VPN to see your saved profiles."', ':'),
        ('openvpn-type', 'type=openvpn', 'type=wireguard'),
        ('plugin-absent-imports', '[[ $plugin_state == present ]]', '[[ true ]]'),
        ('case-blind-conf', '  *.conf) type=wireguard ;;', '  *.[cC][oO][nN][fF]) type=wireguard ;;'),
        ('other-extension-imports', 'file to import."; exit 69 ;;', 'file to import."; type=wireguard ;;'),
    ]
    for name, old, new in controls:
        assert source.count(old) == 1, name
        mutant = root / (name + '.sh')
        mutant.write_text(source.replace(old, new))
        try:
            suite(mutant)
        except AssertionError:
            print('vpn-import: control=' + name + ' red')
        else:
            raise AssertionError('surviving control: ' + name)
print('vpn-import: passed')
PY
