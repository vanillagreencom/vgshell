# Saved VPN and WireGuard profiles by uuid over the nmcli stand-in, with
# the readings of scripts/fixtures/vpn/: each row state, a missing plugin
# read from the core's .name file probe with an Install action, the
# details of an expanded profile, Remove profile behind its confirmation,
# the bar icon,
# the Updates section, Import, detached editor actions and the privacy of nmcli's output. Switches,
# Remove and Import are pressed with the pointer and reach recorded nmcli
# and the fixture terminal only; a held stand-in reply shows a change in
# flight. The switch of a profile that reads Needs password opens the
# password prompt, in System Settings beside the profile and in the
# dropdown over its own Pane; a planted stand-in password typed there
# reaches only the stdin of `nmcli connection up uuid U passwd-file
# /dev/stdin`, which the private nmcli double of network.sh
# (fixtures/devices/network-join-nmcli.py) records by digest, and is read
# absent from status, configuration, the log and every recorded argv.
# With the kill switch's step set up in the fakes' tree, its switches
# write the state file and a connect waits for the table armed for it.
# There a WireGuard connect writes connection.autoconnect yes before its
# up; an off writes no before its down, with the step set up or not, and
# still asks for the down when the list reads the profile dropped.
# NetworkManager's autoconnect rule, played over
# the recorded nmcli calls, brings Lab tunnel back with no press after a
# drop and after a wake the shared logind stand-in announces on Power's
# watch, while the state file keeps it meant on; once the user turns it
# off, the rule leaves it off.
# Connect automatically, with a Wi-Fi profile on the trusted list pressed
# in System Settings, connects the chosen profile when a Wi-Fi profile on
# no list comes up, as NetworkManager's device signal reaches the shell
# through the mock's wlan0 (fixtures/devices/network.py), and not when the
# trusted one does. The mock's enp10s0 under a wired profile draws one
# Trusted networks row; its switch saves the network by its router, read
# through the nmcli and ip stand-ins, and the cable connecting again
# connects nothing with the same router and Lab tunnel with another.
# A Nord city choice uses the complete recorded public catalog and
# recommendation, with curl and NetworkManager stood in. Its designated
# single-peer UUID receives one peer replacement, retaining allowed IPs
# and port; only an initially connected profile receives down/up.
# An armed rewrite waits for its new endpoint acknowledgement while keeping
# intent. Closing after the write lets it finish; closing before it writes
# cancels it. Failed writes and unavailable allowances release the change
# without reconnecting.
# Controls on a disposable installed copy reverse the toggle
# route, remove on Cancel, remove without the confirmation, break the
# Import callback, drop Import's availability guard and put the password
# on nmcli's argv, corrupt the detached editor argv, and drop the
# autoconnect write, which leaves Lab tunnel down after its drop.
# loads: scripts/smoke/rows/device-fakes.sh scripts/smoke/rows/start-order.sh -- state another row leaves
# loads: config/system/kill-switch/vgs-kill-switch config/system/kill-switch/vgs-kill-switch-recover.service config/system/kill-switch/vgs-kill-switch-status.socket config/system/kill-switch/vgs-kill-switch-status@.service config/system/kill-switch/vgs-kill-switch.path config/system/kill-switch/vgs-kill-switch.service bin/vgshell-system bin/vgshell-tui -- a load past a process the row runs, or a copy
# loads: shell/Hosts/PaneHost.qml shell/Hosts/SummonHost.qml shell/Hosts/NoticeHost.qml -- a startup file the row observes
# loads: scripts/smoke/fixtures/devices/* scripts/fixtures/vpn/* -- a fixture a harness function the row calls starts or reads
set -euo pipefail
expected_errors+=('plugins: hidden by a higher-precedence plugin with the same id: vgs[.]vpn')
devices_ready vpn || return 0
vpn_saved="$sandbox/vpn-shell-before.json"
cp -- "$home/.config/vgshell/shell.json" "$vpn_saved"
vpn_fixtures="$repo/scripts/fixtures/vpn"
vpn_home=9d76b882-ead1-4c49-8675-7be6431d5f71
vpn_office=95ea5c2d-312f-4a84-8fd1-9ebc0a4a7581
vpn_travel=5b1c0a9e-2f43-4d7a-9a51-0c3e6e1d2b84
vpn_campus=2e8f4d1a-7c6b-4f3e-8a29-6d5b4c3a2f10
vpn_branch=76ceb7f0-0f5b-4315-9f38-2af0937bb726
vpn_lab=c41d7e02-58b3-4a6f-9e1d-3f2a0b8c7d65
vpn_list_argv=(-t -f NAME,UUID,TYPE,STATE connection show)
# Private text the stand-in's answers carry: nmcli's own lines, the
# certificate path and user vpn.data holds, the WireGuard peer keys and
# the name of the secret a failed connect asked for. None may reach the
# log, the published status or a drawn text.
vpn_private='office-ca\.pem|/home/fixture|fixture-user|xTIBA5rboUvnH4htodjb6e697QjLERt1NAB4mZqp8Dg|HIgo9xNzJMWLKASShiTqIybxZ0U3wGLiUeJ1PKf8ykw|allowed-ips|passwd-file|journalctl|private-key|nm-l2tp-auth-dialog|Unknown reason|PRIVATE-FIXTURE-PROFILE-ERROR'

vpn_refresh() { ipc vgs.vpn invoke refresh ""; }
vpn_act() { ipc vgs.vpn invoke action "{\"kind\":\"$1\",\"id\":\"$2\"}"; }
vpn_profiles() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles"); k=sys.argv[1]; print("unpublished" if v is None else json.dumps(v[k]) if k in v else "absent")' "$1"; }
# The published rows as [uuid, name, type, state, service, server, address, failure].
vpn_rows() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles"); print("unpublished" if v is None else json.dumps([[r[k] for k in ("uuid","name","type","state","service","server","address","failure")] for r in v["rows"]]))'; }
vpn_call_count() { device_calls nmcli | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
# The `connection VERB` calls nmcli recorded from index FROM on, VERB one
# of up, down or delete.
vpn_changes() { # FROM
  device_calls nmcli | py_reply 'import json,sys; print(json.dumps([c for c in json.load(sys.stdin)[int(sys.argv[1]):] if c[:1] == ["connection"] and c[1:2] in (["up"], ["down"], ["delete"])]))' "$1"
}
# NetworkManager's autoconnect rule for UUID, played over the nmcli calls
# recorded from index FROM on: `activated` when its last
# connection.autoconnect write is yes and no `connection down` came after
# its last up or modify, else "". It starts at no, as px13's Nord profile
# reads. A profile comes back by itself only while autoconnect is yes
# (nm-settings-nmcli(5) connection.autoconnect), and one deactivated on
# request is blocked from autoconnecting until it is modified or
# activated (nmcli(1) connection down).
vpn_nm_autoconnect() { # UUID FROM
  device_calls nmcli | py_reply 'import json,sys
uuid, on, blocked = sys.argv[1], False, False
for c in json.load(sys.stdin)[int(sys.argv[2]):]:
    if c[:4] == ["connection", "modify", "uuid", uuid]:
        blocked = False
        if c[4:5] == ["connection.autoconnect"]: on = c[5] == "yes"
    elif c == ["connection", "up", "uuid", uuid]: blocked = False
    elif c == ["connection", "down", "uuid", uuid]: blocked = True
print("activated" if on and not blocked else "")' "$1" "$2"
}
# The connection.autoconnect writes and the ups and downs nmcli recorded
# from index FROM on.
vpn_reconnect_calls() { # FROM
  device_calls nmcli | py_reply 'import json,sys; print(json.dumps([c for c in json.load(sys.stdin)[int(sys.argv[1]):] if c[1:2] in (["up"], ["down"]) or "connection.autoconnect" in c]))' "$1"
}
vpn_marker() { [[ -f $1 ]] && echo 1 || echo 0; }
# vpn_plant [UUID=STATE|UUID=-]...: list.txt answered for the list read,
# each named profile's STATE set and `-` dropped, and details.txt's blocks
# of the listed VPN profiles answered for the detail read of that uuid
# set, whose argv names the uuids sorted.
vpn_plant() {
  local uuids argv=(-t -f connection.uuid,vpn.service-type,vpn.data,wireguard.peers connection show) uuid
  uuids="$(python3 - "$vpn_fixtures" "$sandbox/vpn-list.txt" "$sandbox/vpn-details.txt" "$@" <<'PY'
import os, sys
fixtures, list_out, details_out, *overrides = sys.argv[1:]
states = dict(o.split("=", 1) for o in overrides)
lines, vpns = [], []
for line in open(os.path.join(fixtures, "list.txt")).read().splitlines():
    if not line:
        continue
    name, uuid, kind, state = line.rsplit(":", 3)
    state = states.get(uuid, state)
    if state == "-":
        continue
    lines.append(":".join([name, uuid, kind, state]))
    if kind in ("vpn", "wireguard"):
        vpns.append(uuid)
blocks = {}
for block in open(os.path.join(fixtures, "details.txt")).read().split("\n\n"):
    head = block.strip().split("\n")[0]
    blocks[head.split(":", 1)[1]] = block.strip()
with open(list_out, "w") as out:
    out.write("\n".join(lines))
with open(details_out, "w") as out:
    out.write("\n\n".join(blocks[u] for u in sorted(vpns)))
print(" ".join(sorted(vpns)))
PY
)" || return 1
  for uuid in $uuids; do argv+=(uuid "$uuid"); done
  device_reply nmcli 0 "$(cat -- "$sandbox/vpn-list.txt")" "${vpn_list_argv[@]}"
  device_reply nmcli 0 "$(cat -- "$sandbox/vpn-details.txt")" "${argv[@]}"
}
# vpn_hold [--tool NAME] MARKER ARGV...: the planted nmcli reply for ARGV waits for
# $devices_dir/MARKER, recording MARKER.waiting once the call arrives.
vpn_hold() { # [--tool NAME] MARKER ARGV...
  local tool=nmcli
  if [[ $1 == --tool ]]; then tool="$2"; shift 2; fi
  rm -f -- "${devices_dir:?}/$1" "${devices_dir:?}/$1.waiting"
  python3 - "$devices_dir/replies/$tool.json" "$@" <<'PY'
import json, os, sys
path, marker, argv = sys.argv[1], sys.argv[2], sys.argv[3:]
rows = json.load(open(path))
next(row for row in rows if row["argv"] == argv)["wait"] = marker
json.dump(rows, open(path + ".next", "w"))
os.replace(path + ".next", path)
PY
}
vpn_release() { : >"$devices_dir/$1"; }
vpn_unhold() { rm -f -- "${devices_dir:?}/$1" "${devices_dir:?}/$1.waiting"; }

# The service's location operation and its published phase.
vpn_nord() { ipc vgs.vpn invoke nord "$1"; }
vpn_nord_phase() {
  ipc smoke readInstance service vgs.vpn nordState | py_reply 'import json,sys; v=json.load(sys.stdin); print(v.get("phase", "unpublished") if isinstance(v,dict) else "unpublished")'
}
vpn_nord_problem() {
  ipc smoke readInstance service vgs.vpn nordState | py_reply 'import json,sys; v=json.load(sys.stdin); print(bool(v.get("problem")) if isinstance(v,dict) else "unpublished")'
}
vpn_nord_profile() { # KIND, UUID AND LOCATION AS JSON
  ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; p=json.load(sys.stdin)["nordProfile"]; print(json.dumps([p["kind"],p["uuid"],p["location"]]))'
}
vpn_nord_status() { # KEY FIELD
  ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[sys.argv[1]].get(sys.argv[2])))' "$@"
}
vpn_nord_suggested_city() {
  vpn_nord_status nordState suggestion | py_reply 'import json,sys; print((json.load(sys.stdin) or {}).get("cityId","absent"))'
}
vpn_nord_first_view() {
  ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys
items=json.load(sys.stdin)
def in_view(name):
    child=next((item for item in items if item["name"]==name and item["visible"]),None)
    if child is None: return False
    _, top, _, height=child["box"]; parent=child["parent"]
    while parent>=0:
        ancestor=items[parent]
        if ancestor["type"]=="ScrollArea":
            _, edge, _, room=ancestor["box"]
            return height>0 and edge<=top and top+height<=edge+room
        parent=ancestor["parent"]
    return False
print(json.dumps(all(in_view(name) for name in ("vpn-nord-section","vpn-kill-switch"))))'
}
vpn_nord_lease() { ipc vgs.vpn invoke lease "{\"id\":\"vpn-smoke-nord-discovery\",\"open\":$1}"; }
# Replace only the named peer records in the saved-profile read. The list
# and its UUID-sorted argv remain identical across the editor cases.
vpn_nord_detail_reply() { # original|different-endpoint|second-match
  local details
  details="$(python3 - "$sandbox/vpn-details.txt" "$1" "$vpn_lab" "$vpn_home" "$vpn_nord_hostname" <<'PYVPNNORDDETAIL'
import pathlib, sys
path, mode, lab, home, hostname = sys.argv[1:]
blocks = pathlib.Path(path).read_text().split("\n\n")
if mode == "different-endpoint":
    index = next(i for i, block in enumerate(blocks) if block.startswith("connection.uuid:" + lab + "\n"))
    assert blocks[index].count("[2001:db8::1]:51820") == 1
    blocks[index] = blocks[index].replace("[2001:db8::1]:51820", "192.0.2.19:51820")
elif mode == "second-match":
    index = next(i for i, block in enumerate(blocks) if block.startswith("connection.uuid:" + home + "\n"))
    peer, _ = blocks[index].split(", ", 1)
    assert peer.count("203.0.113.10:51820") == 1
    blocks[index] = peer.replace("203.0.113.10:51820", hostname + ":51820")
else:
    assert mode == "original"
print("\n\n".join(blocks))
PYVPNNORDDETAIL
)" || return 1
  device_reply nmcli 0 "$details" "${vpn_nord_details_argv[@]}"
}
vpn_nord_profile_state() {
  ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {}; print(next((r["state"] for r in v.get("rows",[]) if r["uuid"]==sys.argv[1]), "absent"))' "$vpn_lab"
}
# Every nmcli call except a narrowly scoped public read is an effect.
# An extra property write or a broad/secret read therefore remains in the
# transcript compared below instead of disappearing behind a verb filter.
vpn_nord_effects() { # FROM
  device_calls nmcli | py_reply 'import json,sys
rows=json.load(sys.stdin)[int(sys.argv[1]):]; uuid=sys.argv[2]
def public_read(c):
    if c == ["--escape","no","-g","wireguard.peers","connection","show","uuid",uuid]:
        return True
    if c == ["-t","-f","NAME,UUID,TYPE,STATE","connection","show"]:
        return True
    fields=("connection.uuid,vpn.service-type,vpn.data,wireguard.peers","GENERAL.STATE,IP4.ADDRESS")
    return (len(c)>5 and c[:2]==["-t","-f"] and c[2] in fields and c[3:5]==["connection","show"]
            and len(c[5:])%2==0 and all(part=="uuid" for part in c[5::2])
            and all(not part.startswith("-") for part in c[6::2]))
print(json.dumps([c for c in rows if not public_read(c)]))' "$1" "$vpn_lab"
}
vpn_nord_expected_effects() { # PEER STATE
  python3 -c 'import json,sys; uuid,peer,state=sys.argv[1:]; calls=[["connection","modify","uuid",uuid,"wireguard.peers",peer]]; calls += [["connection","down","uuid",uuid],["connection","up","uuid",uuid],["-t","-f","GENERAL.STATE,GENERAL.IP-IFACE","connection","show","uuid",uuid]] if state=="activated" else []; print(json.dumps(calls))' "$vpn_lab" "$1" "$2"
}
vpn_nord_http_count() { device_calls curl | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
vpn_nord_http() { device_calls curl | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[int(sys.argv[1]):]))' "$1"; } # FROM
vpn_nord_root_count() { device_calls vgs-kill-switch | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
vpn_nord_retried() { # FROM: a second read follows the stale endpoint answer
  device_calls vgs-kill-switch | py_reply 'import json,sys; print(len(json.load(sys.stdin))-int(sys.argv[1]) >= 2)' "$1"
}

# A profile row as drawn, `KEY|CHECKED|LOCKED|SPINNER|TONE`: the state key
# VpnLogic.rowView gave it, whether its switch is on and holds a disabled
# reason, whether its spinner shows and its secondary line's tone;
# `absent` for a row not drawn.
vpn_row() { # UUID NAME
  local view checked reason spinner tone
  view="$(ipc smoke readMatchingDescendant window vgs.vpn ProfileRow objectName "vpn-profile:$1" view)" || return 1
  [[ $view == \{* ]] || { echo absent; return 0; }
  checked="$(ipc smoke readMatchingDescendant window vgs.vpn Switch objectName "vpn-profile-toggle:$1" checked)" || return 1
  reason="$(ipc smoke readMatchingDescendant window vgs.vpn Switch objectName "vpn-profile-toggle:$1" disabledReason)" || return 1
  spinner="$(ipc smoke readMatchingDescendant window vgs.vpn Spinner objectName "vpn-profile-spinner:$1" visible)" || return 1
  tone="$(ipc smoke readMatchingDescendant window vgs.vpn NavigationRow text "$2" secondaryTone)" || return 1
  py_reply 'import json,sys; v=json.load(sys.stdin); print("|".join([v["key"], sys.argv[1], "locked" if sys.argv[2] not in ("\"\"", "absent") else "free", sys.argv[3], json.loads(sys.argv[4]) if sys.argv[4].startswith("\"") else sys.argv[4]]))' \
    "$checked" "$reason" "$spinner" "$tone" <<<"$view"
}
# An expanded profile's details as drawn, `TYPE|SERVER|ADDRESS|REMOVE`:
# each value as JSON, `hidden` for a row not shown, and whether Remove
# profile shows; `closed` while the details are hidden.
vpn_details() { # UUID
  local shown part out=() value visible
  shown="$(ipc smoke readMatchingDescendant window vgs.vpn QQuickColumn objectName "vpn-details:$1" visible)" || return 1
  [[ $shown == true ]] || { echo closed; return 0; }
  for part in type server address; do
    visible="$(ipc smoke readMatchingDescendant window vgs.vpn DisplayedText objectName "vpn-$part:$1" visible)" || return 1
    value="$(ipc smoke readMatchingDescendant window vgs.vpn DisplayedText objectName "vpn-$part:$1" text)" || return 1
    if [[ $visible == true ]]; then out+=("$value"); else out+=(hidden); fi
  done
  out+=("$(ipc smoke readMatchingDescendant window vgs.vpn RowAction objectName "vpn-remove:$1" visible)") || return 1
  (IFS='|'; echo "${out[*]}")
}
vpn_expanded() { ipc smoke readMatchingDescendant window vgs.vpn ProfileRow objectName "vpn-profile:$1" expanded; }
# The bar icon as drawn, `ICON|SPINNING|TONE`, the tone `warning` when
# its icon draws in the theme's warning colour, else `calm`; `hidden`
# while it hides. The theme writes a colour `#aarrggbb` and the probe
# reads one drawn as `#rrggbbaa`.
vpn_bar() {
  local key shown icon spinning colours warning
  key="$(bar_key)" || return 1
  shown="$(ipc smoke readInstance "$key" vgs.vpn visible)" || return 1
  [[ $shown == true ]] || { echo hidden; return 0; }
  icon="$(ipc smoke readDescendant "$key" vgs.vpn BarItem iconName)" && spinning="$(ipc smoke readDescendant "$key" vgs.vpn BarItem spinning)" \
    && colours="$(ipc smoke itemColours "$key" vgs.vpn BarItem Icon)" && warning="$(ipc smoke themeValue color.warning)" || return 1
  [[ $warning == \"#* ]] || { echo "warning=$warning"; return 0; }
  py_reply 'import json,sys; w=sys.argv[3].strip("\""); w="#" + w[3:] + w[1:3]; print("|".join([sys.argv[1].strip("\""), sys.argv[2], "warning" if any(c == w for b in json.load(sys.stdin) for c in b) else "calm"]))' \
    "$icon" "$spinning" "$warning" <<<"$colours"
}
# Whether the bar icon's tooltip names NEEDLE, such as a profile's name.
vpn_tooltip_names() { ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem tooltip | py_reply 'import json,sys; print(json.dumps(sys.argv[1] in json.load(sys.stdin)))' "$1"; }
vpn_focus() { ipc smoke activeFocusItem window vgs.vpn; }
vpn_named() { ipc smoke readMatchingDescendant "$1" vgs.vpn "$2" objectName "$3" "$4"; } # HOST TYPE NAME PROPERTY
vpn_confirm() { vpn_named window Dialog vpn-remove-confirm visible; }
# The password prompt in HOST: whether it shows, and whether its title
# names NAME.
vpn_prompt() { vpn_named "$1" ConnectPrompt vpn-connect-prompt visible; } # HOST
vpn_prompt_names() { vpn_named "$1" ConnectPrompt vpn-connect-prompt title | py_reply 'import json,sys; print(json.dumps(sys.argv[1] in json.load(sys.stdin)))' "$2"; } # HOST NAME
# A profile row's state key as HOST draws it.
vpn_key() { vpn_named "$1" ProfileRow "vpn-profile:$2" view | py_reply 'import json,sys; print(json.load(sys.stdin)["key"])'; } # HOST UUID
# A published row's failure, as JSON.
vpn_failure() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {"rows": []}; print(next((json.dumps(r["failure"]) for r in v["rows"] if r["uuid"] == sys.argv[1]), "absent"))' "$1"; }
# Whether the published change in flight says a password went with it.
vpn_action_password() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; a=(json.load(sys.stdin).get("profiles") or {}).get("action"); print(json.dumps(None if a is None else a.get("password")))'; }
vpn_tooltip() { ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem tooltip; }
vpn_flyout_shown() { ipc_visibility shown hidden smoke instanceGeometry panel vgs.vpn; }
# `pane` while the shown prompt and the shown Scrim are children of the
# flyout's Pane and the Scrim covers the whole Pane, header and footer
# included; else `elsewhere` with what was found.
vpn_prompt_placed() { ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys
items=json.load(sys.stdin); find=lambda f: next((n for n,i in enumerate(items) if f(i)), None)
prompt=find(lambda i: i["name"]=="vpn-connect-prompt" and i["visible"]); scrim=find(lambda i: i["type"]=="Scrim" and i["visible"])
pane=None if prompt is None else items[prompt]["parent"]
placed=pane is not None and pane>=0 and items[pane]["type"]=="Pane" and scrim is not None and items[scrim]["parent"]==pane and items[scrim]["box"]==items[pane]["box"]
print("pane" if placed else "elsewhere prompt=%s scrim=%s parent=%s" % (prompt, scrim, None if pane is None or pane<0 else items[pane]["type"]))'; }
# Adapt the dropdown's named switch lookup to the harness's one pointer
# settling owner. The local lookup functions disappear with the subshell.
vpn_flyout_press() ( # UUID
  # Geometry says a row exists even when the ScrollArea clips its switch.
  # Move the viewport with the same wheel input a user has before aiming.
  switch_view() {
    ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys
items=json.load(sys.stdin)
switch=next((item for item in items if item["name"]==sys.argv[1] and item["visible"]),None)
view=next((item for item in items if item["type"]=="ScrollArea" and item["visible"]),None)
if not switch or not view: print("absent"); sys.exit()
x,y,w,h=view["box"]; sx,sy,sw,sh=switch["box"]
if y <= sy and sy+sh <= y+h: print("in-view")
else: print(int(x+w/2),int(y+h/2),1 if sy>=y else -1)' "vpn-profile-toggle:$1"
  }
  local at x y direction
  at="$(switch_view "$1")" || return 1
  if [[ $at != in-view ]]; then
    [[ $at != absent ]] && read -r x y direction <<<"$at" || return 1
    wheel "$x" "$y" "$((3 * direction))" || return 1
    expect_poll "wheel brings the profile switch inside the flyout viewport" in-view switch_view "$1"
    [[ $(switch_view "$1") == in-view ]] || return 1
  fi
  control_box() {
    ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys; r=[i["box"] for i in json.load(sys.stdin) if i["name"] == sys.argv[1] and i["visible"]]; print(json.dumps(r[0]) if r else "absent")' "vpn-profile-toggle:$1"
  }
  control_hovered() { vpn_named panel Switch "vpn-profile-toggle:$1" hovered; }
  click_item "$1" "" "" ""
)
vpn_dropdown_open() { # LABEL
  rest_pointer && click_centre "$(bar_key)" vgs.vpn || fail "$1: the click on the VPN widget failed"
  expect_poll "$1: the VPN widget opens its dropdown" shown vpn_flyout_shown
  summon_drawn panel vgs.vpn || fail "$1: the dropdown never drew a frame"
}

# The password connect's private nmcli double: network.sh's
# fixtures/devices/network-join-nmcli.py, which records each call's argv
# with the password replaced, whether any argv held it, and whether its
# stdin, read to its end, has the digest of the line it expects; it never
# records the line. nmcli's other calls go to the stand-in. The planted
# password carries a leading and a trailing space and a backslash, which
# nmcli would strip or unescape unless VGS escapes them.
vpn_connect_dir="$sandbox/vpn-connect"
vpn_connect_owned=false
vpn_planted=' vpn-smoke-planted\secret '
# vpn_connect_world failed|ok hold|run: the double's world; `hold` keeps
# the connect at the double, after its record, until a world without it.
vpn_connect_world() { # OUTCOME HOLD
  python3 - "$vpn_connect_dir/world.json" "$vpn_planted" "$1" "$2" <<'PYVPNWORLD'
import hashlib, json, os, pathlib, sys
path, secret, outcome, hold = sys.argv[1:]
# The passwd-file line for the planted password, escaped by hand: each
# edge space as \040 and the backslash doubled (VGS-1932 verify-first § 2).
assert secret == " vpn-smoke-planted\\secret ", secret
line = "vpn.secrets.password:\\040vpn-smoke-planted\\\\secret\\040\n"
world = {"secret_codes": list(map(ord, secret)), "stdin_digest": hashlib.sha256(line.encode()).hexdigest(),
         "hold": "up" if hold == "hold" else None}
if outcome == "failed":
    world["fail"] = {"up": "failed"}
# Replaced whole: a held double reads the world while it waits.
pathlib.Path(path + ".next").write_text(json.dumps(world))
os.replace(path + ".next", path)
PYVPNWORLD
}
vpn_connect_stand_over() {
  local command="$shim/nmcli" saved
  saved="$(sentinel_saved "$command")" || return
  if [[ $vpn_connect_owned == true || -e $saved || -L $saved ||
        -e $command.next || -L $command.next ]]; then
    fail "vpn: the nmcli stand-in is already owned"
    return 1
  fi
  mkdir -p -- "$vpn_connect_dir" || return
  vpn_connect_owned=true
  printf '#!/usr/bin/env bash\nif [[ " $* " == *" passwd-file "* ]]; then exec python3 %q %q %q %q "$@"; fi\nexec %q "$@"\n' \
    "$repo/scripts/smoke/fixtures/devices/network-join-nmcli.py" "$vpn_connect_dir/world.json" "$vpn_connect_dir/calls" "$vpn_connect_dir/ready" \
    "$saved" | sentinel_stand_over "$command"
}
vpn_connect_count() { python3 - "$vpn_connect_dir/calls" <<'PYVPNCOUNT'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
print(len(p.read_text().splitlines()) if p.exists() else 0)
PYVPNCOUNT
}
# vpn_connect_record N: `private-stdin` when the double's Nth call is
# exactly nmcli's passwd-file connect of Travel L2TP by uuid, no argv held
# the password, and its stdin, read to its end, matched the escaped line;
# `pending` before the call, else `invalid`.
vpn_connect_record() { python3 - "$vpn_connect_dir/calls" "$1" "$vpn_travel" <<'PYVPNCALLS'
import json, pathlib, sys
path, n, uuid = pathlib.Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
rows = [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []
if len(rows) < n:
    print("pending")
else:
    r = rows[n - 1]
    valid = r["argv"] == ["connection", "up", "uuid", uuid, "passwd-file", "/dev/stdin"] and r["operation"] == "up"
    valid = valid and not r["argv_secret"] and not r["helper_argv_secret"] and r.get("stdin_ok") is True
    print("private-stdin" if valid else "invalid")
PYVPNCALLS
}
# vpn_planted_absent: `clean` while the planted password's distinctive
# middle is absent from the published status, the user's configuration,
# the instance log, the stand-ins' recorded argv, replies and the
# authentication log, and the double's records, and no argv the double
# recorded held the password; else `leaked`.
vpn_planted_absent() {
  local status
  status="$(ipc smoke statusValues vgs.vpn)" || return 1
  python3 - "$status" "$vpn_connect_dir/calls" "$home/.config/vgshell" "$instance_log" "$devices_dir/calls" "$devices_dir/replies" "$vpn_connect_dir" "$auth_log" <<'PYVPNPRIVATE'
import json, pathlib, sys
needle = "vpn-smoke-planted"
texts = [sys.argv[1]]
for name in sys.argv[3:]:
    path = pathlib.Path(name)
    if not path.exists():
        continue
    files = [path] if path.is_file() else [f for f in sorted(path.rglob("*")) if f.is_file()]
    texts.extend(f.read_text(errors="replace") for f in files)
calls = pathlib.Path(sys.argv[2])
rows = [json.loads(line) for line in calls.read_text().splitlines()] if calls.exists() else []
argv_clean = all(not r["argv_secret"] and not r["helper_argv_secret"] for r in rows)
print("clean" if argv_clean and all(needle not in text for text in texts) else "leaked")
PYVPNPRIVATE
}
vpn_answer() { printf '%s|%s\n' "$(vpn_profiles state)" "$(vpn_profiles count)"; }
vpn_empty_action() { vpn_named window EmptyState vpn-empty actionText | py_reply 'import json,sys; print("offered" if json.load(sys.stdin) else "none")'; }
# Whether any private text is drawn in System Settings or published.
vpn_drawn_private() { ipc smoke itemTexts window vgs.system DisplayedText | py_reply 'import json,re,sys; print(json.dumps(any(re.search(sys.argv[1], t) for row in json.load(sys.stdin) for t in row)))' "$vpn_private"; }
vpn_status_private() { ipc smoke statusValues vgs.vpn | py_reply 'import json,re,sys; print(json.dumps(re.search(sys.argv[1], json.dumps(json.load(sys.stdin))) is not None))' "$vpn_private"; }
# Whether System Settings draws any Install plugin action.
vpn_install_drawn() { vpn_named window RowAction "vpn-install-plugin:$vpn_office" visible; }
vpn_openvpn_requirement() { ipc shell listPlugins | py_reply 'import json,sys; print(next(r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"]=="vgs.vpn" for r in p["requirements"] if r["name"]=="org.freedesktop.NetworkManager.openvpn"))'; }

# vpn_scoped_press SCOPE NAME TYPE TEXT: one pointer press on the control
# TYPE reading TEXT in the SCOPE item drawing NAME, brought into System
# Settings' view first. vpn_press NAME TYPE TEXT presses one in the
# profile row drawing NAME.
vpn_scoped_press() {
  local shown
  shown="$(ipc smoke revealScopedText window vgs.system "$1" "$2" "$3" "$4")" || return 1
  [[ $shown =~ ^[0-9.]+$ ]] || { echo "vpn_press: no $3 '$4' in $2: $shown" >&2; return 1; }
  [[ $(view_at_rest window vgs.system "$2") == \{* ]] || { echo "vpn_press: the view holding $2 is not at rest" >&2; return 1; }
  click_item "scoped:System Settings" window vgs.vpn "$1" "$2" "$3" "$4"
}
vpn_press() { vpn_scoped_press ProfileRow "$@"; }
vpn_expand() { # LABEL UUID NAME
  [[ $(vpn_expanded "$2") == true ]] && return 0
  vpn_press "$3" NavigationRow "$3" || { fail "$1: the row of $3 could not be pressed"; return 0; }
  expect_poll "$1: $3 expands" true vpn_expanded "$2"
}
vpn_dialog_press() { click_item "window:System Settings" window vgs.vpn Button "$1"; }
vpn_pane_action_press() { # TEXT
  local shown
  shown="$(ipc smoke revealText window vgs.system Button "$1")" || return 1
  [[ $shown =~ ^[0-9.]+$ ]] || return 1
  [[ $(view_at_rest window vgs.system "$1") == \{* ]] || return 1
  click_item "window:System Settings" window vgs.vpn Button "$1"
}
vpn_import_press() { vpn_pane_action_press "Import a VPN file"; }
vpn_editor_calls() { device_calls nm-connection-editor; }
vpn_editor_tail() { vpn_editor_calls | py_reply 'import json,sys; r=json.load(sys.stdin); print(json.dumps(r[-1]) if r else "absent")'; }
vpn_editor_count() { vpn_editor_calls | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
vpn_editor_requirement() { ipc shell listPlugins | py_reply 'import json,sys; print(next(r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"]=="vgs.vpn" for r in p["requirements"] if r["name"]=="nm-connection-editor"))'; }
vpn_editor_drawn() { ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys; print(json.dumps([i["name"] for i in json.load(sys.stdin) if i["visible"] and (i["name"].startswith("vpn-editor-add") or i["name"].startswith("vpn-edit:"))]))'; }
vpn_editor_step() { # LABEL create|edit
  local before
  read_count before "$1: editor calls are unreadable" vpn_editor_count
  if [[ $2 == create ]]; then
    vpn_pane_action_press "Add with connection editor" || fail "$1: Add could not be pressed"
  else
    vpn_expand "$1" "$vpn_home" "Home tunnel"
    vpn_press "Home tunnel" RowAction "Edit in connection editor" || fail "$1: Edit could not be pressed"
  fi
  expect_poll "$1: exactly one editor starts detached" "$((before + 1))" vpn_editor_count
  if [[ $2 == create ]]; then
    expect "$1: Add passes the VPN create argv" '["--create", "--type=vpn"]' vpn_editor_tail
  else
    expect "$1: Edit passes the published uuid" "[\"--edit=$vpn_home\"]" vpn_editor_tail
  fi
}
vpn_editor_missing_step() { # create|edit
  local before
  read_count before "missing $1: editor calls are unreadable" vpn_editor_count
  if [[ $1 == create ]]; then
    vpn_pane_action_press "Add with connection editor" || fail "missing Add could not be pressed"
  else
    vpn_expand "missing Edit" "$vpn_home" "Home tunnel"
    vpn_press "Home tunnel" RowAction "Edit in connection editor" || fail "missing Edit could not be pressed"
  fi
  expect_poll "missing $1: the editor requirement notice opens" '["vgs.vpn", ["nm-connection-editor"], ["nm-connection-editor"], false]' notice_shown
  expect "missing $1: the click starts no editor" "$before" vpn_editor_count
  expect_poll "missing $1: the install notice holds the keyboard" true ipc smoke noticeFocused
  type_keys -k Escape || fail "missing $1: Escape failed"
  expect_poll "missing $1: Escape closes the install notice" null notice_shown
}

vpn_focus_roundtrip() { # LABEL [COMMAND ARG...]
  local label="$1" address
  shift
  rest_pointer || fail "$label: the pointer could not leave Settings"
  if open_other "$sandbox/vpn-focus.log"; then
    expect_poll "$label: the other window holds the keyboard" false window_keyboard vgs.system
    if (($# > 0)); then "$@"; fi
    address="$(window_address "System Settings")" || fail "$label: Settings address is unreadable"
    expect "$label: focus returns to System Settings" ok hypr dispatch "hl.dsp.focus({ window = \"address:$address\" })"
    expect_poll "$label: System Settings holds the keyboard" true window_keyboard vgs.system
    close_other "$label: the owned focus fixture closes"
  else
    fail "$label: the focus fixture did not open"
  fi
}
vpn_editor_change_server() {
  python3 - "$devices_dir/replies/nmcli.json" <<'PYEDITOR'
import json,os,sys
path=sys.argv[1]
rows=json.load(open(path))
row=next(r for r in rows if r["argv"][:3] == ["-t","-f","connection.uuid,vpn.service-type,vpn.data,wireguard.peers"])
assert row["stdout"].count("ipsec.example.net") == 1
row["stdout"]=row["stdout"].replace("ipsec.example.net","edited.example.net")
json.dump(rows,open(path+".next","w"))
os.replace(path+".next",path)
PYEDITOR
}
# The editor stand-in records argv and exits. The harness's existing
# toplevel fixture supplies a real leave/return of System Settings focus.
vpn_editor_return_step() {
  vpn_expand "editor return" "$vpn_branch" "Branch IPsec"
  device_reply nm-connection-editor 0 "" "--edit=$vpn_branch"
  vpn_press "Branch IPsec" RowAction "Edit in connection editor" || fail "editor return: Edit could not be pressed"
  expect_poll "editor return: Edit reaches the recorder" "[\"--edit=$vpn_branch\"]" vpn_editor_tail
  vpn_focus_roundtrip "editor return" vpn_editor_change_server
  expect_poll "editor return: Branch IPsec's sign-in failure clears" 'off|false|free|false|' vpn_row "$vpn_branch" "Branch IPsec"
  expect "editor return: Home tunnel's unrelated sign-in failure stays" 'sign-in|false|locked|false|' vpn_row "$vpn_home" "Home tunnel"
  expect "editor return: Travel L2TP's unrelated password requirement stays" '"needs-password"' vpn_failure "$vpn_travel"
  expect_poll "editor return: the unchanged UUID rereads its edited server" '"Cisco IPsec (vpnc)"|"edited.example.net"|hidden|true' vpn_details "$vpn_branch"
  vpn_plant "$vpn_home="
  expect "editor return: the pane closes before reopening" ok ipc shell hide window vgs.system
  expect "editor return: a replacement pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  vpn_expand "editor return replacement" "$vpn_branch" "Branch IPsec"
  expect_poll "editor return: reopening rereads the same UUID's restored server" '"Cisco IPsec (vpnc)"|"ipsec.example.net"|hidden|true' vpn_details "$vpn_branch"
}

# The steps the controls run again on a mutated copy.
# The off switch of Lab tunnel connects it: the press hands nmcli `up` by
# uuid, and while that reply is held the row shows the change in flight
# with its switch held on and the bar spins.
vpn_connect_step() { # LABEL
  local before
  device_reply nmcli 0 "" connection up uuid "$vpn_lab"
  vpn_hold vpn-up-hold connection up uuid "$vpn_lab"
  read_count before "$1: nmcli calls are unreadable" vpn_call_count
  vpn_press "Lab tunnel" Switch "" || fail "$1: the switch of Lab tunnel could not be pressed"
  expect_poll "$1: the off switch hands NetworkManager up with the uuid" "[[\"connection\", \"up\", \"uuid\", \"$vpn_lab\"]]" vpn_changes "$before"
  expect_poll "$1: the connect is held at the stand-in" 1 vpn_marker "$devices_dir/vpn-up-hold.waiting"
  expect_poll "$1: Connecting spins with the switch held on and locked" 'connecting|true|locked|true|' vpn_row "$vpn_lab" "Lab tunnel"
  expect_poll "$1: the bar spins while the profile connects" 'shield|true|calm' vpn_bar
  expect "$1: the bar tooltip names the connecting profile" true vpn_tooltip_names "Lab tunnel"
  vpn_plant "$vpn_lab=activated"
  vpn_release vpn-up-hold
  expect_poll "$1: the change ends" null vpn_profiles action
  expect_poll "$1: Lab tunnel reads Connected" 'connected|true|free|false|' vpn_row "$vpn_lab" "Lab tunnel"
  vpn_unhold vpn-up-hold
}
# Remove profile opens the confirmation, which takes the focus on Cancel
# and has handed nmcli nothing.
vpn_remove_ask_step() { # LABEL UUID NAME
  local before
  device_reply nmcli 0 "" connection delete uuid "$2"
  read_count before "$1: nmcli calls are unreadable" vpn_call_count
  vpn_expand "$1" "$2" "$3"
  vpn_press "$3" RowAction "Remove profile" || fail "$1: Remove profile of $3 could not be pressed"
  expect_poll "$1: the confirmation shows" true vpn_confirm
  expect_poll "$1: Cancel holds the focus" '["Button","Cancel"]' vpn_focus
  expect "$1: asking removes nothing" '[]' vpn_changes "$before"
  vpn_ask_mark="$before"
}
# Cancel closes it, hands nmcli no delete and gives the focus back to
# Remove profile.
vpn_remove_cancel_step() { # LABEL UUID
  vpn_dialog_press Cancel || fail "$1: Cancel could not be pressed"
  expect_poll "$1: Cancel closes the confirmation" false vpn_confirm
  expect_poll "$1: the focus returns to Remove profile" true vpn_named window RowAction "vpn-remove:$2" activeFocus
  expect "$1: Cancel records no connection delete" '[]' vpn_changes "$vpn_ask_mark"
}
vpn_cancel_steps() { vpn_remove_ask_step "$@"; vpn_remove_cancel_step "$1" "$2"; } # LABEL UUID NAME
vpn_import_step() { # LABEL
  forget_record
  vpn_import_press || fail "$1: Import a VPN file could not be pressed"
  expect_poll "$1: Import hands the terminal the declared TUI" "$(words vgs.vpn/import tui/import.sh)" recorded_tail
  expect_run_end "$1: the import fixture ends" vgs.vpn/import
}
vpn_import_refused_step() { # LABEL
  forget_record
  expect "$1: Import refuses without NetworkManager" 'refused: import=unavailable' ipc vgs.vpn invoke import ""
  expect "$1: the refused import starts no TUI" absent recorded
}
# vpn_control LOG FN ARGS...: FN run as a must-fail control, its output
# in LOG; prints how many of its checks failed.
vpn_control() { (failures=0 behaviour_failures=0; "${@:2}" >"$1" 2>&1; echo "$failures"); }
vpn_control_failed() { [[ $1 -gt 0 ]] && echo failed || echo passed; }

expected_errors+=('vpn: refused: profile=state' 'vpn: operation=profile-up completion=failed code=4$' 'vpn: operation=profile-read completion=failed code=8$'
  'vpn: operation=profile-up completion=failed code=2$')
vpn_scan_kept="$sandbox/vgshell-scan.vpn-kept"
vpn_editor_kept="$sandbox/vpn-editor-kept"
vpn_nord_curl_kept="$sandbox/vpn-nord-curl-kept"
vpn_nord_curl_active=false
vpn_wake_active=false
vpn_kill_fixture_active=false
vpn_portal_checks_active=false
vpn_copy="$home/.config/vgshell/plugins/vgs.vpn"
vpn_installed_module=""

vpn_restore_editor() {
  local status=0
  if [[ -e $vpn_editor_kept/recorder || -L $vpn_editor_kept/recorder ]]; then
    mv -T -- "$vpn_editor_kept/recorder" "$shim/nm-connection-editor" || status=1
  fi
  if [[ -L $vpn_editor_kept/host ]]; then
    mv -T -- "$vpn_editor_kept/host" "$shell_host_path/nm-connection-editor" || status=1
  fi
  return "$status"
}

vpn_restore_nmcli() {
  local saved status=0
  if [[ -e $sandbox/vpn-nmcli-hidden || -L $sandbox/vpn-nmcli-hidden ]]; then
    mv -T -- "$sandbox/vpn-nmcli-hidden" "$shim/nmcli" || status=1
  fi
  if [[ $vpn_connect_owned == true ]]; then
    saved="$(sentinel_saved "$shim/nmcli")" || return
    if [[ -e $saved ]]; then sentinel_restore "$shim/nmcli" || status=1; fi
    rm -f -- "${shim:?}/nmcli.next" || status=1
    if ((status == 0)); then vpn_connect_owned=false; fi
  fi
  return "$status"
}

vpn_restore_nord_curl() {
  local status=0
  if [[ $vpn_nord_curl_active == true ]]; then
    device_reply_clear curl || status=1
  fi
  if [[ -e $vpn_nord_curl_kept || -L $vpn_nord_curl_kept ]]; then
    mv -T -- "$vpn_nord_curl_kept" "$shim/curl" || return
  elif [[ $vpn_nord_curl_active == true ]]; then
    rm -f -- "${shim:?}/curl" || return
  fi
  vpn_nord_curl_active=false
  return "$status"
}

vpn_kill_fixture() { # ready|remove
  if [[ $1 == ready ]]; then
    vpn_kill_fixture_active=true
    devices_vpn_kill_tree ready
  else
    devices_vpn_kill_tree remove || return
    vpn_kill_fixture_active=false
  fi
}

vpn_release_plugin() {
  if [[ -n $vpn_installed_module ]]; then
    release_plugin_control vgs.vpn "$vpn_installed_module" || return
    vpn_installed_module=""
  fi
}

vpn_restore_plugin_files() {
  local status=0
  vpn_release_plugin || status=1
  if [[ -f $vpn_scan_kept ]]; then
    mv -T -- "$vpn_scan_kept" "$repo/bin/vgshell-scan" || status=1
  fi
  return "$status"
}

vpn_clear_inputs() {
  local status=0 hold
  device_reply_clear nmcli || status=1
  for hold in vpn-up-hold vpn-delete-hold vpn-nord-modify-hold vpn-nord-cancel-hold vpn-nord-target-hold vpn-nord-suggestion-hold vpn-nord-refresh-hold; do
    vpn_unhold "$hold" || status=1
  done
  rm -f -- "${sandbox:?}"/vpn-{list,details}.txt || status=1
  return "$status"
}

vpn_restore_row() {
  local status=0
  if [[ $vpn_wake_active == true ]]; then
    vpn_wake_restore || status=1
  fi
  vpn_restore_editor || status=1
  vpn_restore_nmcli || status=1
  vpn_restore_nord_curl || status=1
  if [[ -e $sandbox/vpn-nord-recover.timer ]]; then
    mv -T -- "$sandbox/vpn-nord-recover.timer" "$repo/config/system/kill-switch/vgs-kill-switch-recover.timer" || status=1
  fi
  if [[ $vpn_kill_fixture_active == true ]]; then
    vpn_kill_fixture remove || status=1
  fi
  if [[ $vpn_portal_checks_active == true ]]; then
    vpn_net_event checks-off || status=1
  fi
  vpn_restore_plugin_files || status=1
  user_config_restore "$vpn_saved" || status=1
  vpn_clear_inputs || status=1
  return "$status"
}

smoke_row_abandon=(vpn_restore_row)
read_count vpn_private_logged "the instance log is unreadable before the VPN row" log_lines "$vpn_private"
device_reply nm-connection-editor 0 "" --create --type=vpn
device_reply nm-connection-editor 0 "" "--edit=$vpn_home"
# The existing sandbox source-copy mechanism stands in for the scanner's
# system directories. No shipped directory override or live plugin file.
vpn_plugins="$sandbox/vpn-plugins"
mkdir -p -- "$vpn_plugins/lib" "$vpn_plugins/etc"
cp -p -- "$repo/bin/vgshell-scan" "$vpn_scan_kept.next"
mv -T -- "$vpn_scan_kept.next" "$vpn_scan_kept"
python3 -B "$source_repo/scripts/smoke/mutate.py" --vpn-scanner-directories "$sandbox" vpn-plugins
rescan "rescan discovers the recording connection editor"
expect "an empty VPN plugin directory reads OpenVPN missing" missing vpn_openvpn_requirement
expect "VPN enables over its stand-in" ok ipc shell setPluginEnabled vgs.vpn true
expect_poll "the VPN service is built" True record_exists vgs.vpn
expect "System enables for VPN profiles" ok ipc shell setPluginEnabled vgs.system true
terminal_stand_in
terminal_ready vpn
device_reply nmcli 0 "$(cat -- "$vpn_fixtures/address.txt")" -t -f GENERAL.STATE,IP4.ADDRESS connection show uuid "$vpn_home"
device_reply nmcli 0 $'GENERAL.STATE:activated\nIP4.ADDRESS[1]:10.30.0.2/24' -t -f GENERAL.STATE,IP4.ADDRESS connection show uuid "$vpn_lab"

# No saved profile: the bar hides and the pane draws the no-profile line
# with Import a VPN file, and its Updates section.
device_reply nmcli 0 "" "${vpn_list_argv[@]}"
expect "a refresh reads NetworkManager without saved profiles" ok vpn_refresh
expect_poll "NetworkManager answers with no saved profile" '"available"|0' vpn_answer
expect_poll "the VPN icon hides without saved profiles" hidden vpn_bar
expect "the VPN pane opens without saved profiles" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
expect_poll "the no-profile line shows" true vpn_named window EmptyState vpn-empty visible
expect "the no-profile line offers Import a VPN file" offered vpn_empty_action
expect "no profile list draws without profiles" false vpn_named window Section vpn-profiles visible
expect "the pane's Updates section shows while NetworkManager answers" true vpn_named window Section vpn-updates visible
expect "Check every shows in the pane" true vpn_named window Select vpn-poll visible
vpn_editor_step "empty pane Add" create
expect "the empty pane closes" ok ipc shell hide window vgs.system

# The stand-in profiles: Home tunnel connected; Office VPN (OpenVPN),
# Travel L2TP, Branch IPsec and Lab tunnel off; Campus AnyConnect
# OpenConnect.
vpn_plant
expect "a refresh reads the saved profiles" ok vpn_refresh
expect_poll "each VPN profile publishes by uuid with its details and nothing else" \
  "[[\"$vpn_home\", \"Home tunnel\", \"wireguard\", \"activated\", \"\", \"203.0.113.10:51820\", \"10.20.0.2\", \"\"], [\"$vpn_office\", \"Office VPN\", \"vpn\", \"\", \"openvpn\", \"vpn.example.com\", \"\", \"\"], [\"$vpn_travel\", \"Travel L2TP\", \"vpn\", \"\", \"l2tp\", \"l2tp.example.net\", \"\", \"\"], [\"$vpn_campus\", \"Campus AnyConnect\", \"vpn\", \"\", \"openconnect\", \"vpn.example.edu\", \"\", \"\"], [\"$vpn_branch\", \"Branch IPsec\", \"vpn\", \"\", \"vpnc\", \"ipsec.example.net\", \"\", \"\"], [\"$vpn_lab\", \"Lab tunnel\", \"wireguard\", \"\", \"\", \"[2001:db8::1]:51820\", \"\", \"\"]]" vpn_rows
expect "the status publishes no plugin reading of its own" absent vpn_profiles openvpnMissing
expect_poll "a connected profile draws shield-check" 'shield-check|false|calm' vpn_bar
expect "the bar tooltip names the connected profile" true vpn_tooltip_names "Home tunnel"
expect "System Settings opens on VPN" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
expect_poll "the pane draws the profiles" true vpn_named window Section vpn-profiles visible
expect_poll "Home tunnel: Connected with its switch on" 'connected|true|free|false|' vpn_row "$vpn_home" "Home tunnel"
expect "Office VPN: Needs the OpenVPN plugin before a connect, its switch locked" 'plugin-needed|false|locked|false|' vpn_row "$vpn_office" "Office VPN"
vpn_expand "missing OpenVPN details" "$vpn_office" "Office VPN"
expect_poll "a missing OpenVPN plugin offers Install plugin" true vpn_install_drawn
expect "the missing plugin switch is refused over IPC" 'refused: profile=plugin-needed' vpn_act profile-up "$vpn_office"
vpn_press "Office VPN" RowAction "Install plugin" || fail "Install plugin could not be pressed"
expect_poll "Install plugin opens the one core requirement notice" '["vgs.vpn", ["org.freedesktop.NetworkManager.openvpn"], ["org.freedesktop.NetworkManager.openvpn"], false]' notice_shown
expect_poll "the plugin install notice holds the keyboard" true ipc smoke noticeFocused
type_keys -k Escape || fail "Escape could not close the plugin install notice"
expect_poll "Escape closes the plugin install notice" null notice_shown
cat >"$vpn_plugins/lib/nm-openvpn-service.name" <<'VPNPLUGIN'
[VPN Connection]
name=openvpn
service=org.freedesktop.NetworkManager.openvpn
program=/usr/lib/nm-openvpn-service
VPNPLUGIN
rescan "the OpenVPN service file is installed in the stand-in directory"
expect "the installed idle OpenVPN plugin reads present" present vpn_openvpn_requirement
expect_poll "Office VPN: Off and connectable with the service file present" 'off|false|free|false|' vpn_row "$vpn_office" "Office VPN"
expect "the installed plugin hides Install plugin" false vpn_install_drawn
expect "Travel L2TP: Off" 'off|false|free|false|' vpn_row "$vpn_travel" "Travel L2TP"
expect "Campus AnyConnect: Not supported here, its switch locked with its reason" 'unsupported|false|locked|false|' vpn_row "$vpn_campus" "Campus AnyConnect"
expect "Branch IPsec: Off" 'off|false|free|false|' vpn_row "$vpn_branch" "Branch IPsec"
expect "Lab tunnel: Off" 'off|false|free|false|' vpn_row "$vpn_lab" "Lab tunnel"
expect "Updates shows beside the profiles" true vpn_named window Section vpn-updates visible
vpn_expand "Home tunnel details" "$vpn_home" "Home tunnel"
expect_poll "Home tunnel shows its type, server and address" '"WireGuard"|"203.0.113.10:51820"|"10.20.0.2"|true' vpn_details "$vpn_home"
vpn_expand "Office VPN details" "$vpn_office" "Office VPN"
expect_poll "Office VPN shows its type and server, no address" '"OpenVPN"|"vpn.example.com"|hidden|true' vpn_details "$vpn_office"
vpn_expand "Campus AnyConnect details" "$vpn_campus" "Campus AnyConnect"
expect_poll "Campus AnyConnect keeps its details and Remove profile" '"OpenConnect"|"vpn.example.edu"|hidden|true' vpn_details "$vpn_campus"
vpn_editor_step "profile list Add" create
vpn_editor_step "expanded profile Edit" edit
# qml-smoke's existing filtered host PATH is sandbox-owned. Hide its
# optional host link too, so removing the recorder cannot reach the host.
[[ $shell_host_path == "$sandbox/host-path" && -d $shell_host_path && ! -L $shell_host_path ]] || { fail "VPN: the scanner PATH is not sandbox-owned"; return 1; }
mkdir -- "$vpn_editor_kept"
if [[ -e $shell_host_path/nm-connection-editor || -L $shell_host_path/nm-connection-editor ]]; then
  [[ -L $shell_host_path/nm-connection-editor ]] || { fail "VPN: the private editor entry is not a link"; return 1; }
  mv -T -- "$shell_host_path/nm-connection-editor" "$vpn_editor_kept/host"
fi
mv -T -- "$shim/nm-connection-editor" "$vpn_editor_kept/recorder"
rescan "rescan reads the removed editor"
expect_poll "the missing optional editor is reported missing" missing vpn_editor_requirement
vpn_editor_missing_step create
vpn_editor_missing_step edit
vpn_restore_editor
rescan "rescan reads the editor stand-in again"
expect_poll "the editor stand-in is reported present" present vpn_editor_requirement
expect "a locked switch is refused over IPC too" 'refused: profile=unsupported' vpn_act profile-up "$vpn_campus"

vpn_connect_step "connect"
expect_poll "two connected profiles draw shield-check" 'shield-check|false|calm' vpn_bar
expect "the bar tooltip counts the connected profiles" true vpn_tooltip_names 2
device_reply nmcli 0 "" connection down uuid "$vpn_home"
device_reply nmcli 0 "" connection modify uuid "$vpn_home" connection.autoconnect no
device_reply nmcli 0 "" connection modify uuid "$vpn_lab" connection.autoconnect no
read_count vpn_before "disconnect: nmcli calls are unreadable" vpn_call_count
vpn_press "Home tunnel" Switch "" || fail "the switch of Home tunnel could not be pressed"
expect_poll "the on switch writes autoconnect no, with no kill switch, then hands NetworkManager down with the uuid" \
  "[[\"connection\", \"modify\", \"uuid\", \"$vpn_home\", \"connection.autoconnect\", \"no\"], [\"connection\", \"down\", \"uuid\", \"$vpn_home\"]]" vpn_reconnect_calls "$vpn_before"
expect_poll "the disconnect ends" null vpn_profiles action
vpn_plant "$vpn_home=" "$vpn_lab=activated"
expect "a refresh reads Home tunnel off" ok vpn_refresh
expect_poll "Home tunnel: Off" 'off|false|free|false|' vpn_row "$vpn_home" "Home tunnel"
expect "the bar tooltip names the one connected profile" true vpn_tooltip_names "Lab tunnel"
device_reply nmcli 0 "" connection down uuid "$vpn_lab"
expect "Lab tunnel disconnects over IPC" ok vpn_act profile-down "$vpn_lab"
expect_poll "the IPC disconnect ends" null vpn_profiles action
vpn_plant "$vpn_home="
expect "a refresh reads every profile off" ok vpn_refresh
expect_poll "no connected profile draws shield-off" 'shield-off|false|calm' vpn_bar

# Failed connects, classified from nmcli's text alone.
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-secrets-password.txt")" connection up uuid "$vpn_travel"
expect "Travel L2TP connects" ok vpn_act profile-up "$vpn_travel"
expect_poll "Travel L2TP: Needs password, its switch off and free" 'needs-password|false|free|false|' vpn_row "$vpn_travel" "Travel L2TP"
expect_poll "a profile that needs its password draws shield-alert in the warning tone" 'shield-alert|false|warning' vpn_bar
expect "the warning tooltip names the profile" true vpn_tooltip_names "Travel L2TP"
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-secrets-password.txt")" connection up uuid "$vpn_branch"
expect "Branch IPsec connects" ok vpn_act profile-up "$vpn_branch"
expect_poll "Branch IPsec: a password failure of vpnc asks for sign-in details, locked and never Could not connect" 'sign-in|false|locked|false|' vpn_row "$vpn_branch" "Branch IPsec"
expect "the sign-in switch is refused over IPC" 'refused: profile=sign-in' vpn_act profile-up "$vpn_branch"
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-secrets-wireguard.txt")" connection up uuid "$vpn_home"
expect "Home tunnel connects" ok vpn_act profile-up "$vpn_home"
expect_poll "Home tunnel: a WireGuard profile without its key asks for sign-in details, never Could not connect" 'sign-in|false|locked|false|' vpn_row "$vpn_home" "Home tunnel"
vpn_editor_return_step
# The Needs password switch asks for the password beside its profile and
# hands nmcli nothing; Escape closes the prompt, empties its field and
# gives the focus back to the switch.
read_count vpn_before "prompt: nmcli calls are unreadable" vpn_call_count
vpn_press "Travel L2TP" Switch "" || fail "the switch of Travel L2TP could not be pressed"
expect_poll "the Needs password switch opens the password prompt in System Settings" true vpn_prompt window
expect "the prompt names the profile" true vpn_prompt_names window "Travel L2TP"
expect "the prompt draws no retry line before a password was tried" false vpn_named window DisplayedText vpn-password-retry visible
expect_poll "the masked field holds the keys" true vpn_named window TextField vpn-password activeFocus
expect "the field is masked" true vpn_named window TextField vpn-password password
type_keys vpn-smoke-draft
expect_poll "the field takes the typed text" 15 vpn_named window TextField vpn-password length
vpn_focus_roundtrip "ordinary focus with a draft"
expect "ordinary focus keeps the typed password" 15 vpn_named window TextField vpn-password length
expect "ordinary focus keeps the learned password requirement" '"needs-password"' vpn_failure "$vpn_travel"
type_keys -k Escape
expect_poll "Escape closes the prompt" false vpn_prompt window
expect "Escape empties the field" 0 vpn_named window TextField vpn-password length
expect_poll "the focus returns to the switch after Escape" true vpn_named window Switch "vpn-profile-toggle:$vpn_travel" activeFocus
expect "the prompt hands nmcli nothing" '[]' vpn_changes "$vpn_before"
device_reply nm-connection-editor 0 "" "--edit=$vpn_travel"
vpn_expand "saved password" "$vpn_travel" "Travel L2TP"
vpn_press "Travel L2TP" RowAction "Edit in connection editor" || fail "saved password: Edit could not be pressed"
expect_poll "saved password: Edit passes Travel's published UUID" "[\"--edit=$vpn_travel\"]" vpn_editor_tail
device_reply nmcli 0 "" connection up uuid "$vpn_travel"
vpn_focus_roundtrip "saved password editor return"
expect_poll "saved password: the stale requirement clears" '""' vpn_failure "$vpn_travel"
read_count vpn_before "saved password: nmcli calls are unreadable" vpn_call_count
vpn_press "Travel L2TP" Switch "" || fail "saved password: Connect could not be pressed"
expect_poll "saved password: Connect attempts the stored credential by UUID" "[[\"connection\", \"up\", \"uuid\", \"$vpn_travel\"]]" vpn_changes "$vpn_before"
expect_poll "saved password: the plain connect ends" null vpn_profiles action
expect "saved password: Connect opens no password dialog" false vpn_prompt window
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-failed.txt")"$'\nPRIVATE-FIXTURE-PROFILE-ERROR' connection up uuid "$vpn_travel"
read_count vpn_before "retry: nmcli calls are unreadable" vpn_call_count
expect "an IPC retry after the editor runs a plain up" ok vpn_act profile-up "$vpn_travel"
expect_poll "the IPC connect runs up again" "[[\"connection\", \"up\", \"uuid\", \"$vpn_travel\"]]" vpn_changes "$vpn_before"
expect_poll "Travel L2TP: Could not connect in the danger tone" 'failed|false|free|false|danger' vpn_row "$vpn_travel" "Travel L2TP"
expect_poll "the failed connect keeps shield-alert in the warning tone" 'shield-alert|false|warning' vpn_bar
rescan "a requirements rescan starts"
expect_poll "the rescan clears Branch IPsec's sign-in failure" 'off|false|free|false|' vpn_row "$vpn_branch" "Branch IPsec"
expect "the rescan clears Home tunnel's sign-in failure" 'off|false|free|false|' vpn_row "$vpn_home" "Home tunnel"
expect "the rescan keeps Could not connect" 'failed|false|free|false|danger' vpn_row "$vpn_travel" "Travel L2TP"
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-service-missing.txt")" connection up uuid "$vpn_branch"
expect "Branch IPsec connects again" ok vpn_act profile-up "$vpn_branch"
expect_poll "Branch IPsec: Plugin needed from the missing service, locked" 'plugin-needed|false|locked|false|' vpn_row "$vpn_branch" "Branch IPsec"
vpn_expand "Branch IPsec details" "$vpn_branch" "Branch IPsec"
expect_poll "Branch IPsec keeps its details and Remove profile" '"Cisco IPsec (vpnc)"|"ipsec.example.net"|hidden|true' vpn_details "$vpn_branch"
rescan "a requirements rescan after the plugin checks starts"
expect_poll "the rescan keeps the installed OpenVPN plugin connectable" 'off|false|free|false|' vpn_row "$vpn_office" "Office VPN"
expect "the rescan clears Branch IPsec's missing plugin" 'off|false|free|false|' vpn_row "$vpn_branch" "Branch IPsec"
expect "each failed connect logs its operation and code alone" 5 log_lines 'vpn: operation=profile-up completion=failed code=4$'

# Remove profile: Cancel keeps the profile; Remove deletes it by uuid and
# the focus moves to the profile now at its place.
vpn_remove_ask_step "remove" "$vpn_campus" "Campus AnyConnect"
vpn_remove_cancel_step "remove" "$vpn_campus"
vpn_remove_ask_step "remove again" "$vpn_campus" "Campus AnyConnect"
vpn_hold vpn-delete-hold connection delete uuid "$vpn_campus"
vpn_dialog_press Remove || fail "the confirmation's Remove could not be pressed"
expect_poll "the delete is held at the stand-in" 1 vpn_marker "$devices_dir/vpn-delete-hold.waiting"
expect_poll "Campus AnyConnect shows Removing with its spinner" 'removing|false|locked|true|' vpn_row "$vpn_campus" "Campus AnyConnect"
vpn_plant "$vpn_home=" "$vpn_campus=-"
vpn_release vpn-delete-hold
expect_poll "the removed profile leaves the pane" absent vpn_row "$vpn_campus" "Campus AnyConnect"
expect "Remove hands NetworkManager one delete by uuid" "[[\"connection\", \"delete\", \"uuid\", \"$vpn_campus\"]]" vpn_changes "$vpn_ask_mark"
expect_poll "the focus moves to the next profile's row" '["NavigationRow","Branch IPsec"]' vpn_focus
expect_poll "the delete ends" null vpn_profiles action
vpn_unhold vpn-delete-hold

expect "nmcli's output and private values stay out of the log" "$vpn_private_logged" log_lines "$vpn_private"
expect "nmcli's output and private values stay out of the published status" false vpn_status_private
expect "nmcli's output and private values are not drawn" false vpn_drawn_private

expect "System closes after the profile checks" ok ipc shell hide window vgs.system

# The flyout lists the profiles and has no Updates section. The pane's
# own sections stand in FirstView blocks the flyout never shows, so it
# builds none of them: a section it has not built is one it does not show.
vpn_flyout_shows() { # TYPE NAME
  local shown
  shown="$(vpn_named panel "$1" "$2" visible)" || return 1
  [[ $shown == absent ]] && echo false || echo "$shown"
}
expect "the flyout opens" ok ipc shell summon panel vgs.vpn '{}'
expect_poll "the flyout lists the profiles" true vpn_named panel ProfileRow "vpn-profile:$vpn_lab" visible
expect "the flyout has no Updates section" false vpn_flyout_shows Section vpn-updates
expect "the flyout has no Check every" false vpn_flyout_shows Select vpn-poll
expect "the flyout has no Add or Edit action" '[]' vpn_editor_drawn

expect "the flyout closes" ok ipc shell hide panel vgs.vpn

# The password prompt in the dropdown the bar opens. Travel L2TP reads
# Needs password; a press on its switch opens the prompt over the
# dropdown's own Pane and hands the stand-in nmcli nothing. The planted
# password typed there and Return reach only the double's stdin, while
# the connect is held there; the failed connect opens the prompt again with
# its retry line and the bar's password alert, and a later one connects.
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-secrets-password.txt")" connection up uuid "$vpn_travel"
expect "Travel L2TP connects before its password" ok vpn_act profile-up "$vpn_travel"
expect_poll "Travel L2TP needs its password" '"needs-password"' vpn_failure "$vpn_travel"
expect_poll "the bar warns that Travel L2TP needs its password" 'shield-alert|false|warning' vpn_bar
expect "the alert tooltip names Travel L2TP" true vpn_tooltip_names "Travel L2TP"
vpn_alert_tooltip="$(vpn_tooltip)" || vpn_alert_tooltip=unread
[[ $vpn_alert_tooltip == \"* ]] || fail "the needs-password tooltip is unreadable: $vpn_alert_tooltip"
vpn_connect_stand_over
rm -f -- "$vpn_connect_dir/ready"
vpn_connect_world failed hold
vpn_dropdown_open "password"
expect_poll "the dropdown draws Travel L2TP at Needs password" needs-password vpn_key panel "$vpn_travel"
read_count vpn_before "password: nmcli calls are unreadable" vpn_call_count
vpn_flyout_press "$vpn_travel" || fail "the dropdown switch of Travel L2TP could not be pressed"
expect_poll "the Needs password switch opens the prompt in the dropdown" true vpn_prompt panel
expect "the prompt and its scrim draw in the dropdown's own Pane, the scrim over all of it" pane vpn_prompt_placed
expect "the prompt is drawn on no layer of its own" 0 layer_count vgs:dialog
expect "the dropdown prompt names the profile" true vpn_prompt_names panel "Travel L2TP"
expect "no retry line shows before a password was tried" false vpn_named panel DisplayedText vpn-password-retry visible
expect_poll "the dropdown's masked field holds the keys" true vpn_named panel TextField vpn-password activeFocus
expect "the dropdown's field is masked" true vpn_named panel TextField vpn-password password
expect "the switch hands the stand-in nmcli no plain up" '[]' vpn_changes "$vpn_before"
type_keys "$vpn_planted"
expect_poll "the field takes the planted password" "${#vpn_planted}" vpn_named panel TextField vpn-password length
type_keys -k Return
expect_poll "the connect is held at the private nmcli" 1 vpn_marker "$vpn_connect_dir/ready"
expect "nmcli runs passwd-file /dev/stdin by uuid and reads the escaped line to its end, no argv holding the password" private-stdin vpn_connect_record 1
expect_poll "the submit closes the prompt" false vpn_prompt panel
expect "the submit empties the field" 0 vpn_named panel TextField vpn-password length
expect_poll "the focus returns to the switch after the submit" true vpn_named panel Switch "vpn-profile-toggle:$vpn_travel" activeFocus
expect_poll "Travel L2TP reads Connecting in the dropdown" connecting vpn_key panel "$vpn_travel"
expect "the change in flight says a password went, as a flag alone" true vpn_action_password
vpn_connect_world failed run
expect_poll "the failed password connect leaves Travel L2TP asking again" '"password-tried"' vpn_failure "$vpn_travel"
expect_poll "the failed password connect opens the prompt again" true vpn_prompt panel
expect "the reopened prompt shows its retry line" true vpn_named panel DisplayedText vpn-password-retry visible
expect_poll "the reopened prompt's field holds the keys" true vpn_named panel TextField vpn-password activeFocus
expect "the reopened field is empty" 0 vpn_named panel TextField vpn-password length
expect "Travel L2TP still reads Needs password" needs-password vpn_key panel "$vpn_travel"
expect_poll "the bar keeps its password alert in the warning tone" 'shield-alert|false|warning' vpn_bar
expect "the bar tooltip reads as before the first password" "$vpn_alert_tooltip" vpn_tooltip
vpn_connect_world ok hold
expect "the retry prompt stays visible at the moment of typing" true vpn_prompt panel
expect "the retry field keeps focus at the moment of typing" true vpn_named panel TextField vpn-password activeFocus
type_keys "$vpn_planted"
expect_poll "the retry's field takes the planted password" "${#vpn_planted}" vpn_named panel TextField vpn-password length
type_keys -k Return
expect_poll "the retried password connect starts before activation is published" 2 vpn_connect_count
device_reply nmcli 0 $'GENERAL.STATE:activated\nIP4.ADDRESS[1]:10.40.0.2/24' -t -f GENERAL.STATE,IP4.ADDRESS connection show uuid "$vpn_travel"
vpn_plant "$vpn_home=" "$vpn_campus=-" "$vpn_travel=activated"
vpn_connect_world ok run
expect_poll "the retry reads the escaped line to its end, no argv holding the password" private-stdin vpn_connect_record 2
expect_poll "Travel L2TP connects with its password" connected vpn_key panel "$vpn_travel"
expect "the connect clears the tried password" '""' vpn_failure "$vpn_travel"
expect "the prompt stays closed after the connect" false vpn_prompt panel
expect "the double saw the two password connects alone" 2 vpn_connect_count
expect "the switch never handed the stand-in nmcli a plain up" '[]' vpn_changes "$vpn_before"
expect "the planted password is absent from status, configuration, the log and every recorded argv" clean vpn_planted_absent
expect "the password dropdown closes" ok ipc shell hide panel vgs.vpn
vpn_restore_nmcli

# NetworkManager absent: not running, then nmcli missing.
device_reply nmcli 8 "" "${vpn_list_argv[@]}"
expect "a refresh reads NetworkManager not running" ok vpn_refresh
expect_poll "profiles read NetworkManager not running" '"not-running"' vpn_profiles state
expect_poll "the VPN icon hides while NetworkManager does not run" hidden vpn_bar
vpn_import_refused_step "not running"
mv -- "$shim/nmcli" "$sandbox/vpn-nmcli-hidden"
rescan "the scan reads nmcli absent without a host fallback"
expect_poll "profiles read nmcli missing" '"missing"' vpn_profiles state
expect_poll "the VPN icon hides while nmcli is missing" hidden vpn_bar
vpn_restore_nmcli
rescan "the nmcli stand-in returns"

# Connect automatically (VGS-2399): Lab tunnel chosen, Fixture Wi-Fi
# trusted by its switch in System Settings, the poll at 60 s and no view
# open, so the list read NetworkManager's device signal starts decides:
# wlan0's State on the mock goes to activated as the list shows a Wi-Fi
# profile up. The trusted profile connects nothing; Hotel Wi-Fi, on no
# list, brings Lab tunnel up with no press. Lab tunnel turned off on
# purpose stays off on the same network and comes up at the next change.
vpn_hotel=7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d
vpn_wifi=0f3e2d1c-4b5a-4968-8776-5a4b3c2d1e0f
vpn_net_event() { python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" "$1" 2>&1; } # wifi-up|wifi-down|wired|wired-up|wired-down|unwired
# vpn_networks HOTEL FIXTURE LAB: list.txt with Hotel Wi-Fi added, Home
# tunnel off and each named profile's state as nmcli prints it.
vpn_networks() {
  vpn_plant "$vpn_home=" "$vpn_wifi=$2" "$vpn_lab=$3" || return 1
  device_reply nmcli 0 "$(cat -- "$sandbox/vpn-list.txt")"$'\n'"Hotel Wi-Fi:$vpn_hotel:802-11-wireless:$1" "${vpn_list_argv[@]}"
}
# The uuids of the networks the last list read published as up.
vpn_active() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("networks"); print("unpublished" if v is None else json.dumps(v["active"]))'; }
# vpn_auto_settings JSON: the VPN plugin row's keys set to JSON's values,
# a null removing its key, and the configuration read again.
vpn_auto_settings() {
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$1" <<'PYVPNAUTO' || return 1
import json, sys
d = json.load(open(sys.argv[1]))
row = next((r for r in d.setdefault("plugins", []) if r.get("id") == "vgs.vpn"), None)
if row is None:
    row = {"id": "vgs.vpn"}
    d["plugins"].append(row)
for key, value in json.loads(sys.argv[2]).items():
    if value is None:
        row.pop(key, None)
    else:
        row[key] = value
print(json.dumps(d))
PYVPNAUTO
  ipc shell reloadConfig
}
# The trusted networks the configuration holds, by uuid.
vpn_trusted_saved() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); r=next((r for r in d.get("plugins",[]) if r.get("id")=="vgs.vpn"),{}); print(json.dumps([i.get("network") for i in r.get("trustedNetworks",[])]))' "$home/.config/vgshell/shell.json"; }
vpn_auto_change() { # LABEL HOTEL: a network change through wlan0, down then up
  vpn_networks "" "" "" || fail "$1: the list could not be planted"
  expect "$1: wlan0 leaves its network on the mock" ok vpn_net_event wifi-down
  expect_poll "$1: the device signal reads no network up" '[]' vpn_active
  vpn_networks "$2" "$([[ $2 == activated ]] && echo "" || echo activated)" "" || fail "$1: the list could not be planted"
  expect "$1: wlan0 joins a network on the mock" ok vpn_net_event wifi-up
}
device_reply nmcli 0 "" connection up uuid "$vpn_lab"
device_reply nmcli 0 "" connection down uuid "$vpn_lab"
vpn_networks "" "" "" || fail "auto: the list could not be planted"
expect "auto: a refresh reads no network up" ok vpn_refresh
expect_poll "auto: no network reads up" '[]' vpn_active
expect "auto: Lab tunnel connects automatically, read every 60 s" ok vpn_auto_settings "{\"autoConnect\": \"$vpn_lab\", \"pollSeconds\": 60}"
expect "auto: System Settings opens on VPN" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
expect_poll "auto: Connect automatically shows Lab tunnel" '"Lab tunnel"' vpn_named window Select vpn-auto-connect currentText
expect_poll "auto: Trusted networks draws Fixture Wi-Fi untrusted" false vpn_named window Switch "vpn-trusted:$vpn_wifi" checked
expect "auto: Trusted networks draws Hotel Wi-Fi untrusted" false vpn_named window Switch "vpn-trusted:$vpn_hotel" checked
vpn_scoped_press ContentRow "Fixture Wi-Fi" Switch "" || fail "auto: the Trusted networks switch of Fixture Wi-Fi could not be pressed"
expect_poll "auto: the switch saves Fixture Wi-Fi by its profile" "[\"$vpn_wifi\"]" vpn_trusted_saved
expect_poll "auto: Fixture Wi-Fi reads trusted" true vpn_named window Switch "vpn-trusted:$vpn_wifi" checked
expect "auto: System Settings closes" ok ipc shell hide window vgs.system
read_count vpn_before "auto: nmcli calls are unreadable" vpn_call_count
vpn_auto_change "auto trusted" ""
expect_poll "auto trusted: the device signal reads Fixture Wi-Fi up" "[\"$vpn_wifi\"]" vpn_active
expect "auto trusted: a trusted network coming up connects nothing" '[]' vpn_changes "$vpn_before"
expect "auto trusted: no change is in flight" null vpn_profiles action
vpn_auto_change "auto" activated
expect_poll "auto: Hotel Wi-Fi, on no list, brings Lab tunnel up with no press" "[[\"connection\", \"up\", \"uuid\", \"$vpn_lab\"]]" vpn_changes "$vpn_before"
expect_poll "auto: the automatic connect ends" null vpn_profiles action
vpn_networks activated "" activated || fail "auto: the list could not be planted"
expect "auto: a refresh reads Lab tunnel connected" ok vpn_refresh
expect_poll "auto: Lab tunnel reads connected" 1 vpn_profiles activeCount
expect "auto: Lab tunnel is turned off on purpose" ok vpn_act profile-down "$vpn_lab"
expect_poll "auto: the off ends" null vpn_profiles action
read_count vpn_before "auto off: nmcli calls are unreadable" vpn_call_count
vpn_networks activated "" "" || fail "auto off: the list could not be planted"
expect "auto off: a refresh reads Lab tunnel off" ok vpn_refresh
expect_poll "auto off: Lab tunnel reads off" 0 vpn_profiles activeCount
expect "auto off: the same read has Hotel Wi-Fi up" "[\"$vpn_hotel\"]" vpn_active
expect "auto off: Lab tunnel turned off on purpose stays off on the same network" '[]' vpn_changes "$vpn_before"
vpn_auto_change "auto next" activated
expect_poll "auto next: the next network change brings Lab tunnel up again" "[[\"connection\", \"up\", \"uuid\", \"$vpn_lab\"]]" vpn_changes "$vpn_before"
expect_poll "auto next: the automatic connect ends" null vpn_profiles action
expect "auto: wlan0 leaves its network on the mock again" ok vpn_net_event wifi-down

# Wired trust (VGS-2506): Wired connection 1 up on the mock's enp10s0,
# whose interface and router the nmcli and ip stand-ins answer, the router
# as 192.0.2.1 with the hardware address vpn_router plants. With Connect automatically off, the
# row's switch saves the home cable's entry. Then, with Lab tunnel chosen,
# the cable connecting again with the same router connects nothing, and
# with another router's hardware address brings Lab tunnel up with no
# press. Each decision lands with the identity read it waited for, which
# publishes the network's entry again (VpnLogic.wiredCapture).
vpn_wired=3c9d8e7f-6a5b-4c4d-9e3f-2a1b0c9d8e7f
vpn_wired_entry="wired 192.0.2.0/24 02:00:5e:00:53:01"
vpn_wired_list() { # STATE: list.txt, Home tunnel off, with Wired connection 1 at STATE
  vpn_plant "$vpn_home=" "$vpn_wifi=" "$vpn_lab=" || return 1
  device_reply nmcli 0 "$(cat -- "$sandbox/vpn-list.txt")"$'\n'"Wired connection 1:$vpn_wired:802-3-ethernet:$1" "${vpn_list_argv[@]}"
}
vpn_router() { device_reply ip 0 "[{\"dst\":\"192.0.2.1\",\"lladdr\":\"$1\",\"state\":[\"REACHABLE\"]}]" -j neigh show 192.0.2.1 dev enp10s0; } # HARDWARE
# The active wired network's entry the service published, "" for none.
vpn_wired_value() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("wired"); print("unpublished" if v is None else json.dumps(v["value"]))'; }
vpn_wired_change() { # LABEL: enp10s0 leaves its network, then joins it again
  vpn_wired_list "" || fail "$1: the list could not be planted"
  expect "$1: enp10s0 leaves its network on the mock" ok vpn_net_event wired-down
  expect_poll "$1: the device signal reads no network up" '[]' vpn_active
  expect_poll "$1: no wired entry reads published" '""' vpn_wired_value
  vpn_wired_list activated || fail "$1: the list could not be planted"
  expect "$1: enp10s0 joins its network again on the mock" ok vpn_net_event wired-up
  expect_poll "$1: the device signal reads the wired network up" "[\"$vpn_wired\"]" vpn_active
}
device_reply nmcli 0 $'GENERAL.STATE:activated\nGENERAL.IP-IFACE:enp10s0' -t -f GENERAL.STATE,GENERAL.IP-IFACE connection show uuid "$vpn_wired"
device_reply nmcli 0 $'IP4.GATEWAY:192.0.2.1\nIP4.ADDRESS[1]:192.0.2.10/24' -t -f IP4.GATEWAY,IP4.ADDRESS device show enp10s0
vpn_router 02:00:5e:00:53:01
expect "wired: Connect automatically is off" ok vpn_auto_settings '{"autoConnect": null}'
vpn_wired_list activated || fail "wired: the list could not be planted"
expect "wired: the mock's wired devices come up" ok vpn_net_event wired
expect "wired: a refresh reads the wired network up" ok vpn_refresh
expect_poll "wired: Wired connection 1 reads up" "[\"$vpn_wired\"]" vpn_active
expect "wired: System Settings opens on VPN" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
expect_poll "wired: Trusted networks draws the active wired network as one row" true vpn_named window ContentRow vpn-trusted-row-wired visible
expect "wired: its switch reads untrusted" false vpn_named window Switch vpn-trusted-wired checked
vpn_scoped_press ContentRow "Wired connection 1" Switch "" || fail "wired: the Trusted networks switch of Wired connection 1 could not be pressed"
expect_poll "wired: the switch saves the network by its router beside Fixture Wi-Fi" "[\"$vpn_wifi\", \"$vpn_wired_entry\"]" vpn_trusted_saved
expect_poll "wired: the wired network reads trusted" true vpn_named window Switch vpn-trusted-wired checked
expect "wired: System Settings closes" ok ipc shell hide window vgs.system
expect "wired: Lab tunnel connects automatically" ok vpn_auto_settings "{\"autoConnect\": \"$vpn_lab\"}"
read_count vpn_before "wired: nmcli calls are unreadable" vpn_call_count
vpn_wired_change "wired home"
expect_poll "wired home: the router's read publishes the home entry again" "\"$vpn_wired_entry\"" vpn_wired_value
expect "wired home: the same router connects nothing" '[]' vpn_changes "$vpn_before"
expect "wired home: no change is in flight" null vpn_profiles action
vpn_router 02:00:5e:00:53:02
vpn_wired_change "wired hotel"
expect_poll "wired hotel: another router's hardware address brings Lab tunnel up with no press" "[[\"connection\", \"up\", \"uuid\", \"$vpn_lab\"]]" vpn_changes "$vpn_before"
expect_poll "wired hotel: the automatic connect ends" null vpn_profiles action
expect "wired: the mock's wired devices go" ok vpn_net_event unwired
device_reply_clear ip
expect "auto: Connect automatically turns off" ok vpn_auto_settings '{"autoConnect": null, "trustedNetworks": null, "pollSeconds": null}'
vpn_kill_state="$devices_vpn_kill_root/vpn/state"
vpn_kill_file() { if [[ -f $vpn_kill_state ]]; then python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read()))' "$vpn_kill_state"; else echo absent; fi; }
# vpn_kill_write MEANT MODE PORTAL: the state file holding those keys.
vpn_kill_write() { printf 'version=1\nmeant-on=%s\nkill-switch=%s\nportal-until=%s\n' "$1" "$2" "$3" >"$vpn_kill_state"; } # MEANT MODE PORTAL
vpn_kill_text() { python3 -c 'import json,sys; print(json.dumps("version=1\nmeant-on=%s\nkill-switch=%s\nportal-until=%s\n" % tuple(sys.argv[1:])))' "$@"; } # MEANT MODE PORTAL
vpn_kill_read() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("killSwitchState"); print("unpublished" if v is None else json.dumps(v.get(sys.argv[1])))' "$1"; }
vpn_kill_pending() { [[ -e $devices_vpn_kill_root/vpn/pending ]] && echo present || echo absent; }
vpn_kill_problem() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {}; print(json.dumps(v.get("problem") != ""))'; }
# Whether the kill switch's own row carries a problem line.
vpn_kill_failed() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("killSwitchState") or {}; print(json.dumps(v.get("problem", "") != ""))'; }
# vpn_reconnect_steps LABEL: with the kill switch step set up, Lab tunnel
# listed off and the vgs-kill-switch stand-in holding for it, its switch's
# IPC connects it behind the kill switch with autoconnect yes written
# before the up. NetworkManager then drops it without a request, and its
# rule, played by vpn_nm_autoconnect from the connect on, brings it back
# with no press while the state file keeps it meant on. Sets
# vpn_reconnect_from, the call index the connect started at.
vpn_reconnect_steps() { # LABEL
  vpn_kill_write "" block 0
  vpn_plant
  expect "$1: VPN reads Lab tunnel off" ok vpn_refresh
  expect_poll "$1: Lab tunnel reads off" "" vpn_nord_profile_state
  read_count vpn_reconnect_from "$1: nmcli calls are unreadable" vpn_call_count
  expect "$1: Lab tunnel is asked to connect once the table arms" ok vpn_act profile-up "$vpn_lab"
  expect_poll "$1: a table armed for Lab tunnel runs the connect after autoconnect yes" \
    "[[\"connection\", \"modify\", \"uuid\", \"$vpn_lab\", \"connection.autoconnect\", \"yes\"], [\"connection\", \"up\", \"uuid\", \"$vpn_lab\"]]" vpn_reconnect_calls "$vpn_reconnect_from"
  expect_poll "$1: the connect ends" null vpn_profiles action
  expect "$1: the file names Lab tunnel before the connect" "$(vpn_kill_text "$vpn_lab" block 0)" vpn_kill_file
  vpn_plant "$vpn_lab=activated"
  expect "$1: VPN reads Lab tunnel connected" ok vpn_refresh
  expect_poll "$1: Lab tunnel reads connected" activated vpn_nord_profile_state
  vpn_plant "$vpn_lab="
  expect "$1: VPN reads Lab tunnel dropped" ok vpn_refresh
  expect_poll "$1: Lab tunnel reads dropped" "" vpn_nord_profile_state
  expect "$1: the dropped profile stays meant on, so the block holds" "$(vpn_kill_text "$vpn_lab" block 0)" vpn_kill_file
  vpn_plant "$vpn_lab=$(vpn_nm_autoconnect "$vpn_lab" "$vpn_reconnect_from")"
  expect "$1: VPN reads NetworkManager's answer to the drop" ok vpn_refresh
  expect_poll "$1: Lab tunnel is back with no press" activated vpn_nord_profile_state
}
vpn_wake_restore() {
  ipc shell setPluginEnabled vgs.power false >/dev/null || true
  expect_poll "wake: Power releases its service before the transport is restored" False record_exists vgs.power
  # A failed stand-over can leave only the hidden PATH link to restore.
  if [[ $power_gdbus_stood == no || -e $(sentinel_saved "$shim/gdbus") ]]; then
    power_logind_stop || return
  elif [[ -n $power_gdbus_saved && -L $power_gdbus_saved/gdbus ]]; then
    power_restore_gdbus_path || return
  fi
  vpn_wake_active=false
}

# Nord: explicit designation, then one recorded Phoenix choice, over the
# same single-peer profile disconnected, connected, and connected behind
# the kill switch. Home stays connected and is never the target.
vpn_nord_data="$(python3 - "$vpn_fixtures" "$vpn_lab" <<'PYVPNNORD'
import json, pathlib, sys
root, uuid = pathlib.Path(sys.argv[1]), sys.argv[2]
country = next(c for c in json.loads((root / "nord-countries.json").read_text()) if c["code"] == "US")
city = next(c for c in country["cities"] if c["name"] == "Phoenix")
subdivision = next(s for s in country["subdivisions"] if s["id"] == city["subdivision_id"])
server, = json.loads((root / "nord-recommendation-phoenix.json").read_text())
technology = next(t for t in server["technologies"] if t["identifier"] == "wireguard_udp")
key = next(m["value"] for m in technology["metadata"] if m["name"] == "public_key")
block = next(b for b in (root / "details.txt").read_text().split("\n\n") if b.startswith("connection.uuid:" + uuid + "\n"))
peer = next(line.removeprefix("wireguard.peers:") for line in block.splitlines() if line.startswith("wireguard.peers:"))
# This fixture has one peer and one endpoint; do not model a peer parser.
assert ", " not in peer
attrs = peer.split(" ", 1)[1]
assert attrs.count("endpoint=[2001:db8::1]:51820") == 1
replacement = key + " " + attrs.replace("endpoint=[2001:db8::1]:51820", "endpoint=" + server["station"] + ":51820")
print(json.dumps({"kind":"city","countryId":country["id"],"subdivisionId":subdivision["id"],"cityId":city["id"]}, separators=(",",":")))
print(peer)
print(replacement)
print("https://api.nordvpn.com/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp&filters%5Bcountry_city_id%5D=" + str(city["id"]) + "&limit=1")
print(server["station"] + ":51820")
print(server["hostname"])
print(json.dumps({"servers":[{"station":server["station"],"ipv6_station":"2001:db8::1","hostname":server["hostname"],
    "location_ids":[location["id"] for location in server["locations"]]}],"locations":server["locations"]}))
# The country recommendation differs from the city the user chooses.
# Use the catalog's Seattle IDs in the recorded recommendation shape.
seattle = next(c for c in country["cities"] if c["name"] == "Seattle")
washington = next(s for s in country["subdivisions"] if s["id"] == seattle["subdivision_id"])
place = server["locations"][0]["country"]
place["city"], place["subdivision"] = seattle, washington
print(json.dumps([server]))
PYVPNNORD
)" || return 1
mapfile -t vpn_nord_fields <<<"$vpn_nord_data"
vpn_nord_choice="${vpn_nord_fields[0]}"
vpn_nord_old_peer="${vpn_nord_fields[1]}"
vpn_nord_peer="${vpn_nord_fields[2]}"
vpn_nord_recommendation="${vpn_nord_fields[3]}"
vpn_nord_endpoint="${vpn_nord_fields[4]}"
vpn_nord_hostname="${vpn_nord_fields[5]}"
vpn_nord_inventory_body="${vpn_nord_fields[6]}"
vpn_nord_country_body="${vpn_nord_fields[7]}"
vpn_nord_countries=https://api.nordvpn.com/v1/servers/countries
vpn_nord_inventory='https://api.nordvpn.com/v2/servers?limit=20000&fields%5Bstation%5D=1&fields%5Bipv6_station%5D=1&fields%5Bhostname%5D=1&fields%5Blocation_ids%5D=1&fields%5Blocations%5D=1'
vpn_nord_recommend='https://api.nordvpn.com/v1/servers/recommendations?filters%5Bservers_technologies%5D%5Bidentifier%5D=wireguard_udp'
vpn_nord_country="$vpn_nord_recommend&filters%5Bcountry_id%5D=228&limit=1"
vpn_nord_region="$vpn_nord_recommend&filters%5Bcountry_id%5D=228&filters%5Bcountry_subdivision_id%5D=44&limit=1"
vpn_nord_fetch=(-q --fail --silent --show-error --globoff --proto =https --connect-timeout 5 --max-time 10 --max-filesize 2097152)
vpn_nord_modify=(connection modify uuid "$vpn_lab" wireguard.peers "$vpn_nord_peer")
vpn_nord_modify_only="$(vpn_nord_expected_effects "$vpn_nord_peer" "")" || return 1
vpn_nord_expected_http="$(python3 -c 'import json,sys; prefix=sys.argv[3:]; print(json.dumps([prefix+[sys.argv[1]],prefix+[sys.argv[2]]]))' \
  "$vpn_nord_countries" "$vpn_nord_recommendation" "${vpn_nord_fetch[@]}")" || return 1
vpn_nord_python="$(command -v python3)" || return 1
vpn_nord_countries_body="$(cat -- "$vpn_fixtures/nord-countries.json")" || return 1
vpn_nord_recommendation_body="$(cat -- "$vpn_fixtures/nord-recommendation-phoenix.json")" || return 1
if [[ -e $shim/curl || -L $shim/curl ]]; then
  mv -T -- "$shim/curl" "$vpn_nord_curl_kept"
fi
vpn_nord_curl_active=true
# curl is not a device fake. Reuse the generic exact-argv recorder; it
# answers no unplanted command and never delegates to the host downloader.
printf '#!/usr/bin/env bash\nexec %q %q curl %q "$@"\n' \
  "$vpn_nord_python" "$devices_fixtures/stand-in.py" "$devices_dir" >"$shim/curl"
chmod 755 "$shim/curl"
device_reply curl 0 "curl fixture" --version
device_reply curl 0 "$vpn_nord_countries_body" "${vpn_nord_fetch[@]}" "$vpn_nord_countries"
device_reply curl 0 "$vpn_nord_recommendation_body" "${vpn_nord_fetch[@]}" "$vpn_nord_recommendation"
device_reply curl 0 "$vpn_nord_country_body" "${vpn_nord_fetch[@]}" "$vpn_nord_country"
device_reply curl 0 "$vpn_nord_recommendation_body" "${vpn_nord_fetch[@]}" "$vpn_nord_region"
device_reply curl 28 "" "${vpn_nord_fetch[@]}" "$vpn_nord_inventory"
# nmcli --get-values is terse/tabular; --escape no keeps this one field
# raw, rather than backslash-escaping the endpoint's colons (nmcli(1)).
# https://networkmanager.dev/docs/api/latest/nmcli.html
device_reply nmcli 0 "$vpn_nord_old_peer" --escape no -g wireguard.peers connection show uuid "$vpn_lab"
device_reply nmcli 0 "" "${vpn_nord_modify[@]}"
device_reply nmcli 0 "" connection down uuid "$vpn_lab"
device_reply nmcli 0 "" connection up uuid "$vpn_lab"
vpn_kill_fixture_active=true
devices_vpn_kill_tree needed || return 1
device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
rescan "Nord's recording downloader is discovered"
expect "Nord resolves only the row's downloader" "$shim/curl" shell_resolves curl
expect_poll "Nord's case starts without an installed kill switch" false ipc smoke readInstance service vgs.vpn killReady
vpn_plant
expect "Nord profiles refresh before designation" ok vpn_refresh
expect_poll "Nord profiles are available for designation" '"available"' vpn_profiles state
vpn_nord_automatic="[\"automatic\", \"$vpn_lab\", \"Phoenix, United States\"]"
vpn_nord_open='{"kind":"open","id":"vpn-smoke-nord"}'
vpn_nord_close='{"kind":"close","id":"vpn-smoke-nord"}'
vpn_nord_country_choice='{"kind":"suggest","id":"vpn-smoke-nord","countryId":228,"regionId":0}'
vpn_nord_region_choice='{"kind":"suggest","id":"vpn-smoke-nord","countryId":228,"regionId":44}'
vpn_nord_details_argv=(-t -f connection.uuid,vpn.service-type,vpn.data,wireguard.peers connection show)
while IFS= read -r vpn_nord_uuid; do vpn_nord_details_argv+=(uuid "$vpn_nord_uuid"); done \
  < <(sed -n 's/^connection\.uuid://p' "$sandbox/vpn-details.txt")

expect "Nord selects Automatic" ok vpn_nord '{"kind":"profile","uuid":"automatic"}'
vpn_dropdown_open "Nord discovery"
expect_poll "a timed-out inventory is unavailable, not no match" '["unavailable", "", ""]' vpn_nord_profile
expect "the timeout publishes a diagnostic" '"timeout"' vpn_nord_status nordProfile reason
device_reply curl 0 "$vpn_nord_inventory_body" "${vpn_nord_fetch[@]}" "$vpn_nord_inventory"
expect "a refresh retries the inventory without closing the view" ok vpn_refresh
expect_poll "the inventory retry finds the sole Nord peer and its location" "$vpn_nord_automatic" vpn_nord_profile
expect_poll "the real flyout offers the location action" true vpn_named panel RowAction vpn-nord-location visible
expect_poll "the flyout has the kill switch setup fixture" true vpn_named panel RowAction vpn-kill-switch-setup visible
expect_poll "Nord location and the kill switch both fit in the unscrolled flyout" true vpn_nord_first_view
expect "the flyout closes before the editor changes the profile" ok ipc shell hide panel vgs.vpn
expect_poll "the old flyout has closed before its toggle is clicked again" hidden vpn_flyout_shown
vpn_nord_detail_reply different-endpoint || return 1
vpn_dropdown_open "Nord after the editor"
expect_poll "reopening the flyout rereads a same-UUID endpoint" '"no-match"' vpn_nord_status nordProfile reason
expect "the flyout closes" ok ipc shell hide panel vgs.vpn
vpn_nord_detail_reply original || return 1

expect "the Nord test leases the service" ok vpn_nord_lease true
expect_poll "the original peer is inferred again" "$vpn_nord_automatic" vpn_nord_profile
expect "None saves the empty setting" ok vpn_nord '{"kind":"profile","uuid":""}'
expect_poll "saved None wins over the match" '"manual"' vpn_nord_status nordProfile reason
expect "Home can be designated explicitly" ok vpn_nord "{\"kind\":\"profile\",\"uuid\":\"$vpn_home\"}"
expect_poll "a manual designation wins over Lab's match" "[\"manual\", \"$vpn_home\", \"\"]" vpn_nord_profile
expect "Nord returns to Automatic" ok vpn_nord '{"kind":"profile","uuid":"automatic"}'
expect_poll "Automatic returns to Lab" "$vpn_nord_automatic" vpn_nord_profile

# Delay the city response until the saved details change, without
# refreshing the cache. Only the write-time read can see these edits.
for vpn_nord_edit in different-endpoint second-match; do
  expect "automatic $vpn_nord_edit: open on the original match" ok vpn_nord "$vpn_nord_open"
  expect_poll "automatic $vpn_nord_edit: catalog is ready" ready vpn_nord_phase
  vpn_hold --tool curl vpn-nord-target-hold "${vpn_nord_fetch[@]}" "$vpn_nord_recommendation" || return 1
  read_count vpn_nord_before "automatic $vpn_nord_edit: calls are unreadable" vpn_call_count
  expect "automatic $vpn_nord_edit: the picker accepts a city" ok vpn_nord "$vpn_nord_choice"
  expect_poll "automatic $vpn_nord_edit: the city request is held" 1 vpn_marker "$devices_dir/vpn-nord-target-hold.waiting"
  vpn_nord_detail_reply "$vpn_nord_edit" || return 1
  if [[ $vpn_nord_edit == different-endpoint ]]; then
    device_reply nmcli 0 "${vpn_nord_old_peer/\[2001:db8::1\]/192.0.2.19}" \
      --escape no -g wireguard.peers connection show uuid "$vpn_lab" || return 1
  fi
  vpn_release vpn-nord-target-hold
  expect_poll "automatic $vpn_nord_edit: fresh evidence refuses the target" true vpn_nord_status nordState targetRefused
  expect "automatic $vpn_nord_edit: no write, reconnect or extra read" '[]' vpn_nord_effects "$vpn_nord_before"
  vpn_nord_reason=no-match
  [[ $vpn_nord_edit != second-match ]] || vpn_nord_reason=multiple
  expect_poll "automatic $vpn_nord_edit: the normal refresh also sees the edit" "\"$vpn_nord_reason\"" vpn_nord_status nordProfile reason
  expect "automatic $vpn_nord_edit: close the refused picker" ok vpn_nord "$vpn_nord_close"
  vpn_unhold vpn-nord-target-hold
  device_reply curl 0 "$vpn_nord_recommendation_body" "${vpn_nord_fetch[@]}" "$vpn_nord_recommendation"
  device_reply nmcli 0 "$vpn_nord_old_peer" --escape no -g wireguard.peers connection show uuid "$vpn_lab"
  vpn_nord_detail_reply original || return 1
  expect "automatic $vpn_nord_edit: restore original profile details" ok vpn_refresh
  expect_poll "automatic $vpn_nord_edit: the original match returns" "$vpn_nord_automatic" vpn_nord_profile
done

# Hold an in-place details refresh without clearing the published choice.
# A manual city must cancel the optional country request and then pass
# the independent fresh profile and peer checks.
expect "the suggestion picker opens" ok vpn_nord "$vpn_nord_open"
expect_poll "the suggestion picker has a catalog" ready vpn_nord_phase
expect "Arizona asks for a scoped recommendation" ok vpn_nord "$vpn_nord_region_choice"
expect_poll "the region reply suggests Phoenix" 8741960 vpn_nord_suggested_city
vpn_hold vpn-nord-refresh-hold "${vpn_nord_details_argv[@]}" || return 1
expect "the held details refresh starts" ok vpn_refresh
expect_poll "the metadata read is held" 1 vpn_marker "$devices_dir/vpn-nord-refresh-hold.waiting"
expect "the held metadata read retains Automatic" "$vpn_nord_automatic" vpn_nord_profile
vpn_hold --tool curl vpn-nord-suggestion-hold "${vpn_nord_fetch[@]}" "$vpn_nord_country" || return 1
read_count vpn_nord_http_before "suggestion: downloader calls are unreadable" vpn_nord_http_count
read_count vpn_nord_before "suggestion: nmcli calls are unreadable" vpn_call_count
expect "the country starts an optional recommendation" ok vpn_nord "$vpn_nord_country_choice"
expect_poll "the country response is held" 1 vpn_marker "$devices_dir/vpn-nord-suggestion-hold.waiting"
expect "manual Phoenix is accepted during both reads" ok vpn_nord "$vpn_nord_choice"
expect_poll "manual Phoenix supersedes the country request" changing vpn_nord_phase
vpn_release vpn-nord-refresh-hold
expect_poll "manual Phoenix finishes without releasing the country reply" done vpn_nord_phase
expect "only the requested city can replace the selected peer" "$vpn_nord_modify_only" vpn_nord_effects "$vpn_nord_before"
vpn_nord_manual_http="$(python3 -c 'import json,sys; print(json.dumps([sys.argv[3:]+[url] for url in sys.argv[1:3]]))' \
  "$vpn_nord_country" "$vpn_nord_recommendation" "${vpn_nord_fetch[@]}")" || return 1
expect "manual submit requests only the held country and the chosen city" "$vpn_nord_manual_http" vpn_nord_http "$vpn_nord_http_before"
expect "close the manual city picker" ok vpn_nord "$vpn_nord_close"
vpn_unhold vpn-nord-suggestion-hold
vpn_unhold vpn-nord-refresh-hold
device_reply curl 0 "$vpn_nord_country_body" "${vpn_nord_fetch[@]}" "$vpn_nord_country"
vpn_nord_detail_reply original || return 1
expect "the Nord test releases its discovery lease" ok vpn_nord_lease false

expect "the user explicitly designates the single-peer Lab UUID" ok vpn_nord "{\"kind\":\"profile\",\"uuid\":\"$vpn_lab\"}"
for vpn_nord_case in disconnected connected armed-close; do
  vpn_nord_initial=activated
  vpn_nord_end=done
  if [[ $vpn_nord_case == disconnected ]]; then vpn_nord_initial=""; fi
  if [[ $vpn_nord_case == armed-close ]]; then
    vpn_kill_fixture ready
    vpn_kill_write "$vpn_lab" block-lan 1794203888
    device_reply vgs-kill-switch 0 "state=passing reason=tunnel-up blocked=7 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
    rescan "Nord's armed case probes the installed kill switch"
    expect_poll "Nord's armed case reads the kill switch ready" true ipc smoke readInstance service vgs.vpn killReady
    vpn_nord_end=closed
  else
    device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
  fi
  vpn_nord_completed_effects="$(vpn_nord_expected_effects "$vpn_nord_peer" "$vpn_nord_initial")" || return 1
  vpn_plant "$vpn_lab=$vpn_nord_initial"
  expect "Nord reads the profile's initial connection state" ok vpn_refresh
  expect_poll "Nord sees the designated UUID's initial state" "$vpn_nord_initial" vpn_nord_profile_state
  read_count vpn_nord_before "Nord: nmcli calls are unreadable" vpn_call_count
  read_count vpn_nord_http_before "Nord: downloader calls are unreadable" vpn_nord_http_count
  expect "the location picker opens" ok vpn_nord '{"kind":"open","id":"vpn-smoke-nord"}'
  expect_poll "the recorded catalog is ready for a city choice" ready vpn_nord_phase
  vpn_hold vpn-nord-modify-hold "${vpn_nord_modify[@]}"
  expect "the picker chooses the recorded country, subdivision and city" ok vpn_nord "$vpn_nord_choice"
  expect_poll "the city choice reaches NetworkManager's held peer replacement" 1 vpn_marker "$devices_dir/vpn-nord-modify-hold.waiting"
  expect "one UUID-targeted peer argv is the only effect before modify completes" \
    "$vpn_nord_modify_only" vpn_nord_effects "$vpn_nord_before"
  vpn_release vpn-nord-modify-hold
  if [[ $vpn_nord_case == armed-close ]]; then
    expect_poll "the peer rewrite nudges the existing root sync" present vpn_kill_pending
    read_count vpn_nord_root_before "Nord: root status calls are unreadable" vpn_nord_root_count
    expect_poll "the old same-UUID allowance triggers another status read" True vpn_nord_retried "$vpn_nord_root_before"
    expect "the old endpoint acknowledgement runs no reconnect" "$vpn_nord_modify_only" vpn_nord_effects "$vpn_nord_before"
    expect "the allowance wait preserves meant-on, local allowance and sign-in time" "$(vpn_kill_text "$vpn_lab" block-lan 1794203888)" vpn_kill_file
    expect "closing the picker after modify lets the committed operation settle" ok vpn_nord '{"kind":"close","id":"vpn-smoke-nord"}'
    expect "the closed picker still waits on the new allowance" changing vpn_nord_phase
    device_reply vgs-kill-switch 0 "state=passing reason=tunnel-up blocked=7 tunnel=wg-lab profile=$vpn_lab peers=$vpn_nord_endpoint" status
  fi
  expect_poll "the whole location change completes" "$vpn_nord_end" vpn_nord_phase
  expect "only an initially connected profile reconnects, and no other setting or secret is accessed" \
    "$vpn_nord_completed_effects" vpn_nord_effects "$vpn_nord_before"
  expect "the open uses only the public catalog and city recommendation, with no credential argv" \
    "$vpn_nord_expected_http" vpn_nord_http "$vpn_nord_http_before"
  expect "the location picker closes" ok vpn_nord '{"kind":"close","id":"vpn-smoke-nord"}'
  expect_poll "the closed picker releases its operation" closed vpn_nord_phase
  vpn_unhold vpn-nord-modify-hold
  if [[ $vpn_nord_case == armed-close ]]; then
    expect "the completed reconnect preserves kill-switch intent" "$(vpn_kill_text "$vpn_lab" block-lan 1794203888)" vpn_kill_file
    vpn_kill_fixture remove
    rescan "Nord's armed case releases its kill-switch world"
    expect_poll "the kill switch is no longer set up after Nord's armed case" false ipc smoke readInstance service vgs.vpn killReady
  fi
done
# Each failure reaches the real serialized operation at a distinct side
# effect boundary. Protection and cancel refuse before the write; an
# allowance failure after it must keep intent and never reconnect.
for vpn_nord_case in recommendation-cancel modify-failed allowance-failed protection-needed-armed protection-unknown-armed protection-unreadable; do
  vpn_nord_want_phase=failed
  vpn_nord_want_effects="$vpn_nord_modify_only"
  if [[ $vpn_nord_case == allowance-failed || $vpn_nord_case == protection-* ]]; then
    vpn_kill_fixture ready
    vpn_kill_write "$vpn_lab" block-lan 1794203888
    device_reply vgs-kill-switch 0 "state=passing reason=tunnel-up blocked=7 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
    vpn_nord_want_step=ready
    case $vpn_nord_case in
      protection-needed-armed|protection-unreadable)
        device_reply systemctl 1 "" is-enabled --quiet vgs-kill-switch.path
        vpn_nord_want_step=setup
        ;;
      protection-unknown-armed)
        # Missing shipped source makes the setup probe unknown while the
        # installed helper and its kernel table can remain in place.
        mv -T -- "$repo/config/system/kill-switch/vgs-kill-switch-recover.timer" "$sandbox/vpn-nord-recover.timer"
        vpn_nord_want_step=unknown
        ;;
    esac
    rescan "Nord's failure case probes the installed kill switch"
    expect_poll "Nord's $vpn_nord_case reads its setup state" "\"$vpn_nord_want_step\"" vpn_kill_read step
    # Planted only once the step reads setup: a status read the shell makes
    # while it still reads ready logs the refusal as its own failure.
    if [[ $vpn_nord_case == protection-unreadable ]]; then
      device_reply --stderr "vgs-kill-switch: refused: status=unreadable" vgs-kill-switch 1 "" status
    fi
    if [[ $vpn_nord_case == protection-* ]]; then vpn_nord_want_effects='[]'; fi
  else
    device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
  fi
  vpn_plant "$vpn_lab=activated"
  expect "Nord's $vpn_nord_case reads its connected profile" ok vpn_refresh
  expect_poll "Nord's $vpn_nord_case publishes its connected profile" activated vpn_nord_profile_state
  expect "Nord's $vpn_nord_case opens its picker" ok vpn_nord '{"kind":"open","id":"vpn-smoke-nord"}'
  expect_poll "Nord's $vpn_nord_case reads the catalog" ready vpn_nord_phase
  read_count vpn_nord_before "Nord: failure-case nmcli calls are unreadable" vpn_call_count
  if [[ $vpn_nord_case == recommendation-cancel ]]; then
    vpn_nord_want_phase=closed
    vpn_nord_want_effects='[]'
    vpn_hold --tool curl vpn-nord-cancel-hold "${vpn_nord_fetch[@]}" "$vpn_nord_recommendation"
  elif [[ $vpn_nord_case == modify-failed ]]; then
    device_reply nmcli 1 "" "${vpn_nord_modify[@]}"
  elif [[ $vpn_nord_case == allowance-failed ]]; then
    vpn_hold vpn-nord-modify-hold "${vpn_nord_modify[@]}"
  fi
  expect "Nord's $vpn_nord_case starts the city choice" ok vpn_nord "$vpn_nord_choice"
  if [[ $vpn_nord_case == recommendation-cancel ]]; then
    expect_poll "the recommendation is in flight before Cancel" 1 vpn_marker "$devices_dir/vpn-nord-cancel-hold.waiting"
    expect "Cancel closes the picker before any profile write" ok vpn_nord '{"kind":"close","id":"vpn-smoke-nord"}'
  elif [[ $vpn_nord_case == allowance-failed ]]; then
    expect_poll "the old allowance admits the held peer replacement" 1 vpn_marker "$devices_dir/vpn-nord-modify-hold.waiting"
    vpn_release vpn-nord-modify-hold
    device_reply vgs-kill-switch 0 "state=unavailable reason=profile-unread blocked=7 tunnel= profile=$vpn_lab peers=" status
  fi
  expect_poll "Nord's $vpn_nord_case finishes its operation" "$vpn_nord_want_phase" vpn_nord_phase
  expect "Nord's $vpn_nord_case releases the shared profile action" null vpn_profiles action
  expect "Nord's $vpn_nord_case reconnects nothing and accesses no extra setting" "$vpn_nord_want_effects" vpn_nord_effects "$vpn_nord_before"
  if [[ $vpn_nord_case != recommendation-cancel ]]; then
    expect "Nord's $vpn_nord_case publishes its failure" True vpn_nord_problem
    expect "Nord's failed picker closes" ok vpn_nord '{"kind":"close","id":"vpn-smoke-nord"}'
    expect_poll "Nord's failed picker releases its open" closed vpn_nord_phase
  fi
  if [[ $vpn_nord_case == recommendation-cancel ]]; then
    vpn_release vpn-nord-cancel-hold
    device_reply curl 0 "$vpn_nord_recommendation_body" "${vpn_nord_fetch[@]}" "$vpn_nord_recommendation"
    vpn_unhold vpn-nord-cancel-hold
  elif [[ $vpn_nord_case == modify-failed ]]; then
    device_reply nmcli 0 "" "${vpn_nord_modify[@]}"
  else
    expect "Nord's $vpn_nord_case preserves all kill-switch intent" "$(vpn_kill_text "$vpn_lab" block-lan 1794203888)" vpn_kill_file
    if [[ $vpn_nord_case == allowance-failed ]]; then
      device_reply nmcli 0 "" "${vpn_nord_modify[@]}"
      vpn_unhold vpn-nord-modify-hold
    elif [[ $vpn_nord_case == protection-unknown-armed ]]; then
      mv -T -- "$sandbox/vpn-nord-recover.timer" "$repo/config/system/kill-switch/vgs-kill-switch-recover.timer"
    fi
    vpn_kill_fixture remove
    rescan "Nord's failure case releases its kill-switch world"
    expect_poll "the kill switch is not set up after Nord's failure case" false ipc smoke readInstance service vgs.vpn killReady
  fi
done
expect "the row clears its Nord designation" ok vpn_nord '{"kind":"profile","uuid":""}'
vpn_restore_nord_curl

# The kill switch (D129), with the vpn-kill-switch step's world set up in
# the fakes' tree (devices_vpn_kill_tree) and the state file in the world's
# VPN state directory, which the shell reads at its fixed path
# (gpu-fence.sh --vpn-state): the switches' IPC writes the file whole, keeps
# the keys it does not set and leaves the pending file; a WireGuard
# connect writes meant-on first and runs `nmcli connection up` only once
# the vgs-kill-switch stand-in reads the table armed for that profile; a
# reading of the root half's refusal for it runs no connect and puts the
# file's profile back. A switch turned on for a named profile whose table
# never arms, as when the sync service cannot start, reads the failure on
# the switch until a read gives the table. The step set up or undone with
# no scan, as from a terminal, reads on the next press or pane open. A
# tree whose VPN plugin ships no kill switch skips.
vpn_kill_declared="$(jq -r '(.systemSteps // []) | index("vpn-kill-switch") != null' "$repo/shell/plugins/vgs.vpn/manifest.json")"
if [[ $vpn_kill_declared == true ]]; then
  # The refusal's arm-wait line, and the status read the stand-in no
  # longer answers once the step's world is gone.
  expected_errors+=('vpn: operation=kill-switch-arm completion=unavailable reason=endpoint-hostname$' 'vpn: operation=kill-switch-status completion=unreachable code=1$'
    'vpn: operation=kill-switch-on completion=timeout$')
  vpn_plant
  vpn_kill_fixture ready
  device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
  expect "a press before the shell reads the setup is refused" "refused: kill-switch=not-set-up" ipc vgs.vpn invoke kill-switch block
  expect_poll "the refused press reads the kill switch step set up, with no rescan" '"ready"' vpn_kill_read step
  expect_poll "no state file reads off" '"off"' vpn_kill_read mode
  expect_poll "profiles publish behind the kill switch" '"available"' vpn_profiles state
  expect "the switch's IPC turns the kill switch on" ok ipc vgs.vpn invoke kill-switch block
  expect_poll "the service writes kill-switch=block" "$(vpn_kill_text "" block 0)" vpn_kill_file
  expect "the write leaves the pending file" present vpn_kill_pending
  expect "the write leaves no temporary file" '[]' python3 -c 'import json,os,sys; print(json.dumps([n for n in os.listdir(sys.argv[1]) if n.startswith(".state.")]))' "$devices_vpn_kill_root/vpn"
  vpn_kill_write "$vpn_home" block 1794203888
  device_reply vgs-kill-switch 0 "state=holding reason=tunnel-down blocked=0 tunnel=wg-home profile=$vpn_home peers=203.0.113.10:51820" status
  expect "Allow local network's IPC writes block-lan" ok ipc vgs.vpn invoke kill-switch block-lan
  expect_poll "block-lan keeps meant-on and portal-until" "$(vpn_kill_text "$vpn_home" block-lan 1794203888)" vpn_kill_file
  expect_poll "block-lan's wait ends on Home tunnel's table" false vpn_kill_read busy
  device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
  vpn_kill_write "$vpn_lab" off 0
  expect "a failed arm: the switch's IPC starts the change" ok ipc vgs.vpn invoke kill-switch block
  expect_poll "a failed arm: the file names Lab tunnel with the switch on" "$(vpn_kill_text "$vpn_lab" block 0)" vpn_kill_file
  expect_poll "a failed arm: no table for Lab tunnel reads the failure on the switch" true vpn_kill_failed
  expect "a failed arm: Allow local network's IPC starts the change" ok ipc vgs.vpn invoke kill-switch block-lan
  expect_poll "a failed arm: the file keeps Lab tunnel with the local network" "$(vpn_kill_text "$vpn_lab" block-lan 0)" vpn_kill_file
  expect_poll "a failed arm: Allow local network keeps the failure while no table arms" true vpn_kill_failed
  device_reply vgs-kill-switch 0 "state=holding reason=tunnel-down blocked=0 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
  expect "a failed arm: VPN reads the table again" ok vpn_refresh
  expect_poll "a failed arm: the table armed for Lab tunnel ends the failure" false vpn_kill_failed
  device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
  vpn_kill_write "" block 0
  expect "VPN reads the cleared profile" ok vpn_refresh
  vpn_kill_calls="$(vpn_call_count)"
  device_reply vgs-kill-switch 0 "state=unavailable reason=endpoint-hostname blocked=3 tunnel= profile=$vpn_lab peers=" status
  expect "Lab tunnel is asked to connect behind the kill switch" ok vpn_act profile-up "$vpn_lab"
  expect_poll "the root half's refusal of Lab tunnel leaves a problem line" true vpn_kill_problem
  expect_poll "the refusal ends the change" null vpn_profiles action
  expect "the refusal runs no connect" '[]' vpn_changes "$vpn_kill_calls"
  expect "the refusal puts the file's profile back" "$(vpn_kill_text "" block 0)" vpn_kill_file
  device_reply vgs-kill-switch 0 "state=holding reason=tunnel-down blocked=0 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
  device_reply nmcli 0 "Connection successfully activated" connection up uuid "$vpn_lab"
  device_reply nmcli 0 "" connection modify uuid "$vpn_lab" connection.autoconnect yes
  vpn_reconnect_steps reconnect
  # A wake: NetworkManager takes Lab tunnel down for sleep, which is no
  # user request, and the shared logind stand-in announces the wake on
  # Power's one logind watch. Nothing requests a suspend.
  source "$repo/scripts/smoke/power-fakes.sh"
  vpn_wake_active=true
  power_logind_start
  expect "wake: Power enables over the inert logind transport" ok ipc shell setPluginEnabled vgs.power true
  read_count vpn_before "wake: nmcli calls are unreadable" vpn_call_count
  vpn_plant "$vpn_lab="
  expect "wake: VPN reads Lab tunnel down for sleep" ok vpn_refresh
  expect_poll "wake: Lab tunnel reads down" "" vpn_nord_profile_state
  : >"$power_prepare_sleep_signals"
  : >"$power_prepare_sleep_1"
  expect_poll "wake: the logind stand-in sends PrepareForSleep(false)" 1 grep -c . "$power_prepare_sleep_signals"
  expect "wake: the state file keeps Lab tunnel meant on until it is back" "$(vpn_kill_text "$vpn_lab" block 0)" vpn_kill_file
  vpn_plant "$vpn_lab=$(vpn_nm_autoconnect "$vpn_lab" "$vpn_reconnect_from")"
  expect "wake: VPN reads NetworkManager's answer to the wake" ok vpn_refresh
  expect_poll "wake: Lab tunnel is back with no press" activated vpn_nord_profile_state
  expect "wake: the shell made no change across the wake" '[]' vpn_reconnect_calls "$vpn_before"
  vpn_wake_restore
  # The user turns the profile off while the list reads it dropped: the
  # autoconnect write, then the down, since NetworkManager can have brought
  # it back since that read. Here it has not, so nmcli finds no active
  # connection, its exit 10, and the off still completes.
  read_count vpn_before "off: nmcli calls are unreadable" vpn_call_count
  vpn_plant "$vpn_lab="
  device_reply nmcli 10 "" connection down uuid "$vpn_lab"
  expect "off: VPN reads Lab tunnel dropped" ok vpn_refresh
  expect_poll "off: Lab tunnel reads down" "" vpn_nord_profile_state
  expect "off: Lab tunnel's switch turns the dropped VPN off" ok vpn_act profile-down "$vpn_lab"
  expect_poll "off: the off writes autoconnect no, then asks for the down" \
    "[[\"connection\", \"modify\", \"uuid\", \"$vpn_lab\", \"connection.autoconnect\", \"no\"], [\"connection\", \"down\", \"uuid\", \"$vpn_lab\"]]" vpn_reconnect_calls "$vpn_before"
  expect_poll "off: the off ends" null vpn_profiles action
  expect "off: a down that finds nothing active leaves no problem line" false vpn_kill_problem
  expect "off: the state file no longer names Lab tunnel" "$(vpn_kill_text "" block 0)" vpn_kill_file
  expect "off: NetworkManager's rule leaves Lab tunnel off" "" vpn_nm_autoconnect "$vpn_lab" "$vpn_reconnect_from"

  vpn_portal_bounded() {
    local deadline now
    deadline="$(sed -n 's/^portal-until=//p' "$vpn_kill_state")" || return 1
    printf -v now '%(%s)T' -1
    [[ $deadline =~ ^[0-9]+$ ]] && ((deadline > now && deadline - now <= 300)) && echo bounded
  }
  vpn_portal_reason() {
    vpn_kill_read status | py_reply 'import json,sys; print((json.load(sys.stdin) or {}).get("reason", ""))'
  }
  vpn_plant "$vpn_lab=" "$vpn_wifi=activated"
  expect "portal: the private Wi-Fi link is active" ok vpn_net_event wifi-up
  vpn_portal_checks_active=true
  expect "portal: a full connection alone opens no pause" ok vpn_net_event full
  vpn_kill_write "$vpn_lab" block 0
  device_reply vgs-kill-switch 0 "state=holding reason=tunnel-down blocked=0 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
  device_reply nmcli 0 "" connection modify uuid "$vpn_lab" connection.autoconnect no
  expect "portal: refresh from the full Wi-Fi reading" ok vpn_refresh
  expect_poll "portal: Lab tunnel is meant on" "\"$vpn_lab\"" vpn_kill_read meantOn
  expect "portal: the full link keeps the state closed" "$(vpn_kill_text "$vpn_lab" block 0)" vpn_kill_file
  read_count vpn_before "portal: nmcli calls are unreadable" vpn_call_count
  expect "portal: NetworkManager reports Sign in is required" ok vpn_net_event portal
  expect_poll "portal: the service writes a bounded opening" bounded vpn_portal_bounded
  expect "portal: the tunnel is undisturbed before the kernel opens" '[]' vpn_reconnect_calls "$vpn_before"
  device_reply vgs-kill-switch 0 "state=holding reason=portal-open blocked=0 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
  expect "portal: refresh reads the applied kernel exception" ok vpn_refresh
  vpn_portal_paused="[[\"connection\", \"modify\", \"uuid\", \"$vpn_lab\", \"connection.autoconnect\", \"no\"], [\"connection\", \"down\", \"uuid\", \"$vpn_lab\"]]"
  expect_poll "portal: after the kernel opens, NetworkManager takes the VPN down and holds it" "$vpn_portal_paused" vpn_reconnect_calls "$vpn_before"
  expect "portal: a manual connect cannot interrupt sign-in" 'refused: profile=network-sign-in' vpn_act profile-up "$vpn_lab"
  expect "portal: NetworkManager reports the same connection full" ok vpn_net_event full
  expect_poll "portal: full connectivity clears the active deadline" "$(vpn_kill_text "$vpn_lab" block 1)" vpn_kill_file
  expect "portal: clearing the file alone does not authorize reconnect" "$vpn_portal_paused" vpn_reconnect_calls "$vpn_before"
  device_reply vgs-kill-switch 0 "state=holding reason=tunnel-down blocked=0 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
  expect "portal: refresh reads the closed kernel exception" ok vpn_refresh
  expect_poll "portal: reconnect is automatic after the kernel closes" \
    "${vpn_portal_paused%]}, [\"connection\", \"modify\", \"uuid\", \"$vpn_lab\", \"connection.autoconnect\", \"yes\"], [\"connection\", \"up\", \"uuid\", \"$vpn_lab\"]]" \
    vpn_reconnect_calls "$vpn_before"
  expect_poll "portal: the full link returns the state to idle" "$(vpn_kill_text "$vpn_lab" block 0)" vpn_kill_file
  vpn_portal_reset_reply="$(vpn_net_event checks-off)" || return 1
  expect "portal: restore private connectivity configuration" ok printf '%s\n' "$vpn_portal_reset_reply"
  [[ $vpn_portal_reset_reply == ok ]] || return 1
  vpn_portal_checks_active=false
  vpn_kill_fixture remove
  expect "a pane open after the step is undone reads VPN" ok vpn_refresh
  expect_poll "the pane open reads the kill switch step not set up, with no rescan" false ipc smoke readInstance service vgs.vpn killReady
  rescan "the kill switch step's world is gone"
fi

# Publish a complete import fixture or control before the scanner sees it.
vpn_stage_plugin() { # NAME
  local tree="$sandbox/tree-$1"
  mkdir -m 700 -- "$tree" || return
  mkdir -p -- "$tree/shell/plugins" || return
  cp -R -- "$repo/shell/plugins/vgs.vpn" "$tree/shell/plugins/" || return
  vpn_plugin_stage="$tree/shell/plugins/vgs.vpn"
  cp -- "$repo/scripts/smoke/fixtures/tui/vgs.vpn/tui/import.sh" "$vpn_plugin_stage/tui/import.sh"
}

vpn_publish_plugin() {
  vpn_release_plugin &&
    ln -sT -- "$vpn_plugin_stage" "$vpn_copy" || return
  vpn_installed_module="$vpn_plugin_stage"
}

vpn_install_control() { # NAME
  vpn_stage_plugin "$1" &&
    python3 -B "$repo/scripts/smoke/mutate.py" "$1" "$sandbox" &&
    vpn_publish_plugin
}

# The terminal runs the disposable import fixture instead of a shipped TUI.
expect "VPN disables before the import fixture" ok ipc shell setPluginEnabled vgs.vpn false
expect_poll "the service is gone before the import fixture" False record_exists vgs.vpn
vpn_stage_plugin vpn-import-fixture
vpn_publish_plugin
rescan "the import fixture is discovered"
vpn_plant
expect "the import fixture enables" ok ipc shell setPluginEnabled vgs.vpn true
expect_poll "the import fixture reads profiles" '"available"' vpn_profiles state
expect "the import fixture pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
vpn_import_step "import"
expect "System closes after Import" ok ipc shell hide window vgs.system

# Controls mutate the disposable installed copy, never the shipped plugin.
expect "VPN disables before its controls" ok ipc shell setPluginEnabled vgs.vpn false
expect_poll "the disabled service's build record is gone" False record_exists vgs.vpn
vpn_install_control vpn-ui-controls
rescan "the VPN control copy is discovered"
vpn_plant
expect "the VPN control copy enables" ok ipc shell setPluginEnabled vgs.vpn true
expect_poll "control: profiles publish" '"available"' vpn_profiles state
expect "control: the pane opens" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
expect_poll "control: the pane draws Lab tunnel off" 'off|false|free|false|' vpn_row "$vpn_lab" "Lab tunnel"
expect "control: the reversed toggle route fails the connect step" failed vpn_control_failed "$(vpn_control "$sandbox/vpn-toggle-control.log" vpn_connect_step control)"
control_output "$sandbox/vpn-toggle-control.log"
vpn_unhold vpn-up-hold
expect "control: a Cancel that removes fails the Cancel step" failed vpn_control_failed \
  "$(vpn_control "$sandbox/vpn-cancel-control.log" vpn_cancel_steps control "$vpn_campus" "Campus AnyConnect")"
control_output "$sandbox/vpn-cancel-control.log"
expect "control: corrupt editor argv fails the Add step" failed vpn_control_failed "$(vpn_control "$sandbox/vpn-editor-control.log" vpn_editor_step control create)"
control_output "$sandbox/vpn-editor-control.log"
expect "control: the broken Import callback fails the import step" failed vpn_control_failed "$(vpn_control "$sandbox/vpn-import-control.log" vpn_import_step control)"
control_output "$sandbox/vpn-import-control.log"
device_reply nmcli 8 "" "${vpn_list_argv[@]}"
expect "control: a refresh reads NetworkManager not running" ok vpn_refresh
expect_poll "control: profiles read NetworkManager not running" '"not-running"' vpn_profiles state
expect "control: the dropped availability guard fails the refusal step" failed vpn_control_failed "$(vpn_control "$sandbox/vpn-guard-control.log" vpn_import_refused_step control)"
control_output "$sandbox/vpn-guard-control.log"
expect_run_end "control: the unguarded import fixture ends" vgs.vpn/import
expect "control: System closes" ok ipc shell hide window vgs.system
expect "VPN disables before its second control" ok ipc shell setPluginEnabled vgs.vpn false
expect_poll "the first control's service is gone" False record_exists vgs.vpn
vpn_install_control vpn-unconfirmed-remove
rescan "the unconfirmed-remove control is discovered"
vpn_plant
expect "the unconfirmed-remove control enables" ok ipc shell setPluginEnabled vgs.vpn true
expect_poll "control: profiles publish again" '"available"' vpn_profiles state
expect "control: the pane opens again" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
expect_poll "control: the pane draws Campus AnyConnect" 'unsupported|false|locked|false|' vpn_row "$vpn_campus" "Campus AnyConnect"
expect "control: a Remove profile without the confirmation fails the ask step" failed vpn_control_failed \
  "$(vpn_control "$sandbox/vpn-ask-control.log" vpn_remove_ask_step control "$vpn_campus" "Campus AnyConnect")"
control_output "$sandbox/vpn-ask-control.log"
expect_poll "control: the unconfirmed remove ends" null vpn_profiles action
expect "control: System closes again" ok ipc shell hide window vgs.system
# The privacy reader sees a password on nmcli's argv: a copy whose
# VpnLogic hands the password connect's argv the password reads leaked.
expect "VPN disables before its argv control" ok ipc shell setPluginEnabled vgs.vpn false
expect_poll "the second control's service is gone" False record_exists vgs.vpn
vpn_install_control vpn-password-argv
rescan "the argv control is discovered"
vpn_plant
device_reply nmcli 4 "$(cat -- "$vpn_fixtures/up-secrets-password.txt")" connection up uuid "$vpn_travel"
expect "the argv control enables" ok ipc shell setPluginEnabled vgs.vpn true
expect_poll "control: profiles publish for the argv control" '"available"' vpn_profiles state
expect "control: Travel L2TP connects before its password" ok vpn_act profile-up "$vpn_travel"
expect_poll "control: Travel L2TP needs its password" '"needs-password"' vpn_failure "$vpn_travel"
vpn_connect_stand_over
vpn_connect_world ok run
vpn_dropdown_open "control"
expect_poll "control: the dropdown draws Travel L2TP at Needs password" needs-password vpn_key panel "$vpn_travel"
vpn_flyout_press "$vpn_travel" || fail "control: the dropdown switch of Travel L2TP could not be pressed"
expect_poll "control: the switch opens the prompt" true vpn_prompt panel
expect_poll "control: the masked field holds the keys" true vpn_named panel TextField vpn-password activeFocus
type_keys "$vpn_planted"
expect_poll "control: the field takes the planted password" "${#vpn_planted}" vpn_named panel TextField vpn-password length
type_keys -k Return
expect_poll "control: the double records the connect" 3 vpn_connect_count
expect_poll "control: the connect ends" null vpn_profiles action
expect "control: a password on nmcli's argv reads as a leak" leaked vpn_planted_absent
expect "control: the dropdown closes" ok ipc shell hide panel vgs.vpn
vpn_restore_nmcli
rm -rf -- "${sandbox:?}/vpn-connect"
# Reconnect needs VGS's autoconnect write: a copy whose VpnLogic writes
# none leaves Lab tunnel down after the drop.
if [[ $vpn_kill_declared == true ]]; then
  expect "VPN disables before its reconnect control" ok ipc shell setPluginEnabled vgs.vpn false
  expect_poll "the argv control's service is gone" False record_exists vgs.vpn
  vpn_install_control vpn-no-autoconnect
  vpn_plant
  vpn_kill_fixture ready
  device_reply vgs-kill-switch 0 "state=holding reason=tunnel-down blocked=0 tunnel=wg-lab profile=$vpn_lab peers=[2001:db8::1]:51820" status
  device_reply nmcli 0 "Connection successfully activated" connection up uuid "$vpn_lab"
  rescan "the reconnect control is discovered"
  expect "the reconnect control enables" ok ipc shell setPluginEnabled vgs.vpn true
  expect_poll "control: the kill switch step reads set up" '"ready"' vpn_kill_read step
  expect_poll "control: profiles publish for the reconnect control" '"available"' vpn_profiles state
  vpn_control "$sandbox/vpn-reconnect-control.log" vpn_reconnect_steps control >/dev/null
  expect "control: no autoconnect write leaves Lab tunnel down after the drop" 1 \
    grep -c -F "  FAIL  control: Lab tunnel is back with no press: got" "$sandbox/vpn-reconnect-control.log"
  control_output "$sandbox/vpn-reconnect-control.log"
  vpn_kill_fixture remove
  rescan "the reconnect control's kill switch world is gone"
  # Nord's protection-unreadable case plants its refused status once the
  # step reads setup. Planted while the step reads ready, a status read
  # logs the refusal, and the row's own shell-log judge holds that line as
  # an error. The copy marks the line, so the excuse below covers only it.
  expect "VPN disables before its status-order control" ok ipc shell setPluginEnabled vgs.vpn false
  expect_poll "the reconnect control's service is gone" False record_exists vgs.vpn
  vpn_install_control vpn-status-order
  vpn_order_line='vpn-control: operation=kill-switch-status completion=unreadable code=1'
  # vpn_judged LINE: the lines of the row's shell-log window that its judge
  # reads as errors and that hold LINE, counted.
  vpn_judged() { local errors; errors="$(unexpected_log_errors "$instance_log")" || return 1; grep -c -F -e "$1" <<<"$errors" || true; }
  vpn_plant
  vpn_kill_fixture ready
  device_reply vgs-kill-switch 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" status
  rescan "the status-order control is discovered"
  expect "the status-order control enables" ok ipc shell setPluginEnabled vgs.vpn true
  expect_poll "control: the kill switch step reads set up for the status-order control" '"ready"' vpn_kill_read step
  device_reply --stderr "vgs-kill-switch: refused: status=unreadable" vgs-kill-switch 1 "" status
  expect "control: a refresh reads the status while the step reads ready" ok vpn_refresh
  expect_log "control: the refusal planted while the step reads ready is logged" 1 "$vpn_order_line\$"
  expect "control: the row's shell-log judge holds the refusal as an error" 1 vpn_judged "$vpn_order_line"
  expected_errors+=('vpn-control: operation=kill-switch-status completion=(unreadable|unreachable) code=1$')
  vpn_kill_fixture remove
  rescan "the status-order control's kill switch world is gone"
fi
expect "the VPN control copy disables" ok ipc shell setPluginEnabled vgs.vpn false
expect_poll "the VPN control service is gone" False record_exists vgs.vpn
vpn_restore_plugin_files
rescan "the shipped VPN plugin is restored"
user_config_restore "$vpn_saved"
expect "the VPN row restores the configuration" ok ipc shell reloadConfig
vpn_clear_inputs
smoke_row_abandon=()
