#!/usr/bin/env python3
# Synthetic v0.38.1 CLI replies, source: cli/src/native/actions.rs and
# cli/src/output.rs at vercel-labs/agent-browser v0.38.1, read 2026-10-02.
# Literal action checks follow cli/src/native/policy.rs; CLI mappings follow
# cli/src/commands.rs. A CLI command group is not a policy action.
# The socketRefused and launchFailed replies, and their repeat on close, were
# observed from agent-browser 0.38.2 on this host, 2026-10-06, by the VGS-1012
# lane: a client-side socket-path refusal, then a daemon-side launch failure.
# So was the launch action check before every session command, close included,
# and its denial reply; the socket-path refusal comes before any policy check.
# Logs argv, explicit environment and policy. Opens no browser or network.
import json, os, pathlib, sys, time
home = pathlib.Path(os.environ.get('HOME', '/nonexistent'))
# Probe has no HOME. The test's stand-in file stores the fixture root beside it.
root = pathlib.Path(__file__).parent.parent
mode_path = root / 'browser-mode.json'
mode = json.loads(mode_path.read_text()) if mode_path.exists() else {}
args = sys.argv[1:]
with (root / 'browser-calls.jsonl').open('a') as log:
    row = {'args': args, 'env': dict(os.environ)}
    if '--action-policy' in args:
        row['policy'] = json.loads(pathlib.Path(args[args.index('--action-policy') + 1]).read_text())
    log.write(json.dumps(row) + '\n')
if args == ['--version']:
    while mode.get('versionHold') and not (root / 'browser-version-release').exists():
        time.sleep(0.01)
    print('agent-browser ' + mode.get('version', '0.38.1'))
    sys.exit(mode.get('versionExit', 0))
if args == ['skills', 'get', 'core']:
    print('fixture installed core guide')
    sys.exit(mode.get('skillExit', 0))
if args == ['install']:
    mode['missing'] = False
    mode_path.write_text(json.dumps(mode))
    sys.exit(mode.get('installExit', 0))
# Remove only fixed global options. This pins the actual CLI call sequence.
command = args[args.index('--json') + 1:]
session = args[args.index('--session') + 1]
if mode.get('socketRefused'):
    print(json.dumps({'error': "Session name '{}' is too long. Socket path would be 166 bytes (max 103).\n"
                      'Use a shorter session name or set AGENT_BROWSER_SOCKET_DIR to a shorter path.'.format(session),
                      'success': False}, separators=(',', ':')))
    sys.exit(1)
action = {('open',): 'navigate', ('snapshot',): 'snapshot', ('get', 'url'): 'url',
          ('get', 'attr'): 'getattribute', ('click',): 'click', ('fill',): 'fill',
          ('close',): 'close'}.get(tuple(command[:2] if command[0] == 'get' else command[:1]))
policy = row['policy']
def denied(action):
    allow = policy.get('allow')
    refused = action in policy.get('deny', [])
    if allow:
        refused |= action not in allow and policy.get('default', 'deny').lower() == 'deny'
    elif allow is None:
        refused |= policy.get('default', '').lower() == 'deny'
    return refused
if denied('launch'):
    print(json.dumps({'error': "Action 'launch' denied by policy: Action 'launch' is not in the allow list",
                      'success': False}, separators=(',', ':')))
    sys.exit(1)
if denied(action):
    print(json.dumps({'success': False, 'error': "Action '{}' denied by policy".format(action)}))
    sys.exit(1)
url_path = home / ('fixture-url-' + session)
input_marker = home / ('fixture-input-' + session)
url = url_path.read_text() if url_path.exists() else 'https://first.test/page'
# A launch failure answers every later command of the session, close included.
if mode.get('missing'):
    print(json.dumps({'success': False, 'error': 'Chrome not found. Install Chrome or use --executable-path.'}))
    sys.exit(1)
if mode.get('launchFailed'):
    print(json.dumps({'error': 'Failed to launch Chrome at "/nonexistent/chrome": No such file or directory (os error 2)',
                      'success': False}, separators=(',', ':')))
    sys.exit(1)
if command == ['get', 'url'] and mode.get('launchDelayMs'):
    time.sleep(mode['launchDelayMs'] / 1000)
    (root / 'browser-launch-completed').write_text('completed')
if mode.get('malformed') and command != ['close']:
    print('not json')
    sys.exit(0)
# A command refused after a good launch, as a navigation failure is on 0.38.2.
if mode.get('fail') and command not in (['close'], ['get', 'url']):
    print(json.dumps({'success': False, 'error': mode.get('failText', 'fixture failure')}))
    sys.exit(1)
if command[0] == 'open' and mode.get('delayMs'):
    time.sleep(mode['delayMs'] / 1000)
    (root / 'browser-open-completed').write_text('completed')
if command[0] == 'open':
    url = mode.get('redirect', command[1]); url_path.write_text(url)
    data = {'url': url}
elif command == ['get', 'url']:
    data = {'url': mode.get('verifyUrl', url)}
elif command[0] == 'snapshot':
    if mode.get('failReadback') and input_marker.exists():
        print('not json')
        sys.exit(0)
    data = {'origin': mode.get('site', url), 'snapshot': mode.get('text', 'fixture page @e1 @e2 @e3'),
            'refs': {'e1': {'role': 'textbox', 'name': 'Name'}, 'e2': {'role': 'link', 'name': 'Next'},
                     'e3': {'role': 'button', 'name': 'Send'}}}
elif command[:2] == ['get', 'attr']:
    data = {'origin': mode.get('attributeSite', mode.get('site', url)), 'value': mode.get('type', 'text')}
elif command[0] in ('click', 'fill'):
    if mode.get('rejectInput'):
        print(json.dumps({'success': False, 'error': 'fixture-private-vendor-detail'}))
        sys.exit(1)
    if mode.get('unacknowledgedInput'):
        print('not json')
        sys.exit(0)
    if mode.get('failReadback'):
        input_marker.touch()
    data = {'clicked' if command[0] == 'click' else 'filled': mode.get('inputAck', command[1])}
elif command == ['close']:
    if mode.get('closeFail'):
        print(json.dumps({'success': False, 'error': 'close failed'})); sys.exit(0)
    data = {'closed': True}
else:
    print(json.dumps({'success': False, 'error': 'unexpected argv'})); sys.exit(2)
print(json.dumps({'success': True, 'data': data, '_boundary': {'nonce': 'fixture-nonce', 'origin': url}}))
