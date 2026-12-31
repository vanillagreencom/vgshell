# Sourced by scripts/sandbox-shots.sh.

scene_googledrive_ships() { [[ $manager_scene == settings ]] && ships_plugin vgs.google-drive && tree_has shell/plugins/vgs.google-drive/GoogleDriveLogic.js "function headline("; }

# The guide's callout on Settings, independent of the button in Details.
cs_guide_shown() {
  ipc smoke itemValues "$settings_kind" vgs.settings Callout visible,linkText | py_reply 'import json,sys
rows = json.load(sys.stdin)
print(any(row["visible"] and row["linkText"] == sys.argv[1] for row in rows))' "$1"
}

# Every state VGS-1314 sheets, over a local rclone remote that `block`
# holds inside its copy and `fail` fails, and a keyring stand-in with one
# file per account, under secrets/ for the plugin's service and
# old-secrets/ for the service of its name before the rename: no
# credential, keyring or Drive call. A token's file
# holds a stand-in account address on its second line. rclone's local
# backend lists no object ID, and the runner tells a Drive rename from a
# Drive deletion only by the ID its baseline holds (bin/google-drive
# classifyBeforeCopy), so the stand-in's listing gives each file its inode
# as its ID: a rename keeps it, as a rename on Drive keeps the object's ID.
scene_googledrive() { # MODE
  local m="$1" cs="$sandbox/googledrive-$1" host_rclone host_node drive runner pairs_file cs_two_way=false
  local cs_guide_step
  cs_guide_step="$(python3 -c 'import json,sys; print("step" in json.load(open(sys.argv[1])).get("setupGuide", {}))' \
    "$tree/shell/plugins/vgs.google-drive/manifest.json")" || { fail "the Google Drive guide declaration is unreadable"; return; }
  if tree_has shell/plugins/vgs.google-drive/manifest.json '"twoWaySync"'; then cs_two_way=true; fi
  # The node binary itself: a version manager's shim on PATH may not run
  # under the runner's environment, which the stand-in inherits.
  host_node="$(node -e 'process.stdout.write(process.execPath)')" || { fail "googledrive scene: node missing"; return; }
  if ! host_rclone="$(command -v rclone)"; then
    printf 'sandbox-shots: scene=googledrive mode=%s status=not-measured missing=rclone\n' "$m"
    unmeasured=$((unmeasured + 1))
    return 0
  fi
  if [[ -e $shim/rclone ]]; then fail "googledrive scene: $shim/rclone exists"; return; fi
  drive="$cs/drive"
  mkdir -p -- "$cs/secrets" "$cs/old-secrets" "$drive/Documents/Taxes" "$home/googledrive-$m/inbox/agent-uploads"
  automations_stand_ins "$cs/systemd"
  cat >"$shim/rclone" <<SH
#!/usr/bin/env bash
export RCLONE_CONFIG_VGSDRIVE_TYPE=local
unset RCLONE_CONFIG_VGSDRIVE_CLIENT_ID RCLONE_CONFIG_VGSDRIVE_CLIENT_SECRET RCLONE_CONFIG_VGSDRIVE_TOKEN RCLONE_CONFIG_VGSDRIVE_SCOPE
if [[ -f "$cs/block" ]]; then for _ in \$(seq 1 300); do [[ -f "$cs/release" ]] && break; sleep 0.2; done; fi
if [[ -f "$cs/fail" ]]; then echo "Failed to copy: stand-in sync error" >&2; exit 1; fi
# While \`refuse\` exists, Google refuses the stored sign-in, in the words
# of Google's OAuth error code, which rclone repeats.
if [[ -f "$cs/refuse" ]]; then echo 'couldn'"'"'t fetch token: oauth2: "invalid_grant" "Token has been expired or revoked."' >&2; exit 1; fi
cd "$drive" || exit 9
# While \`unreadable\` names files of the Documents folder, one a line, its
# download copies the rest, then prints rclone v1.75.1's lines for files it
# could not open and for each name \`doubled\` says Drive holds twice, and
# exits 1 as rclone did.
if [[ -f "$cs/unreadable" && \${3:-} == copy && \${5:-} == vgsdrive:Documents ]]; then
  mapfile -t gone <"$cs/unreadable"
  mapfile -t twice <"$cs/doubled"
  skip=()
  for rel in "\${gone[@]}"; do skip+=(--exclude "/\$rel"); done
  "$host_rclone" "\$@" "\${skip[@]}" || exit 9
  why="failed to open source object: can't read dangling shortcut"
  for n in 1 2 3; do
    for rel in "\${twice[@]}"; do printf '2026/10/13 00:03:27 NOTICE: %s: Duplicate object found in source - ignoring\\n' "\$rel" >&2; done
    for rel in "\${gone[@]}"; do printf '2026/10/13 00:04:59 ERROR : %s: Failed to copy: %s\\n' "\$rel" "\$why" >&2; done
    printf '2026/10/13 00:04:59 ERROR : Attempt %s/3 failed with %s errors and: %s\\n' "\$n" "\${#gone[@]}" "\$why" >&2
  done
  printf '2026/10/13 00:04:59 NOTICE: Failed to copy with %s errors: last error was: %s\\n' "\${#gone[@]}" "\$why" >&2
  exit 1
fi
list= remote=
for a in "\$@"; do
  case "\$a" in
    lsjson) list=1 ;;
    vgsdrive:*) remote="\${a#vgsdrive:}" ;;
  esac
done
# Local admission listings already describe their own root. Only Drive
# listings need the fixture's object IDs.
[[ -n \$list && \$* == *vgsdrive:* ]] || exec "$host_rclone" "\$@"
# A folder's read-only listing with Drive's owner metadata answers the
# stand-in copies of its doubled names: a local folder holds one file a
# name, and the local backend names no owner.
for a in "\$@"; do
  if [[ \$a == --drive-metadata-owner && -f "$cs/copies/\$remote.json" ]]; then cat -- "$cs/copies/\$remote.json"; exit 0; fi
done
listing="\$("$host_rclone" "\$@")" || exit
printf '%s' "\$listing" | "$host_node" -e '
const fs = require("fs"), path = require("path"), dir = process.argv[1];
const items = JSON.parse(fs.readFileSync(0, "utf8"));
for (const item of items) item.ID = String(fs.statSync(path.join(dir, item.Path)).ino);
if (fs.existsSync(process.argv[2]) && !process.argv.includes("--drive-skip-shortcuts")) {
  const item = items.find(i => i.Path === "Contracts.pdf");
  if (item) item.ID += "\\tlink";
  }
process.stdout.write(JSON.stringify(items));' "$drive/\$remote" "$cs/link" "\$@"
SH
  chmod 755 "$shim/rclone"
  sentinel_stand_over "$shim/secret-tool" <<SH
#!/usr/bin/env bash
store=
case "\${3:-}" in
  vgs-google-drive) store="$cs/secrets" ;;
  vgs-cloud-sync) store="$cs/old-secrets" ;;
esac
if [[ \${1:-} == search && -n \$store && \$# -eq 5 ]]; then
  if [[ -f "\$store/\$5" ]]; then
    printf '[/1]\\nlabel = VGS %s\\nsecret = %s\\n' "\$5" "\$(head -n1 "\$store/\$5")"
    printf 'attribute.service = %s\\nattribute.account = %s\\n' "\$3" "\$5" >&2
    u="\$(sed -n 2p "\$store/\$5")"; [[ -z \$u ]] || printf 'attribute.user = %s\\n' "\$u" >&2
  fi
  exit 0
fi
if [[ \${1:-} == clear && \${2:-} == service && -n \$store && \${4:-} == account && \$# -eq 5 ]]; then
  if [[ -f "\$store/\$5" ]]; then rm -f -- "\${store:?}/\$5"; exit 0; fi
  exit 1
fi
if [[ \${1:-} == store ]]; then
  shift
  [[ \${1:-} == --label=* ]] && shift
  account= user= service=
  while [[ \$# -gt 1 ]]; do
    case "\$1" in
      service) service="\$2" ;;
      account) account="\$2" ;;
      user) user="\$2" ;;
    esac
    shift 2
  done
  if [[ -n \$account && \$service == vgs-google-drive ]]; then
    secret="\$(cat)"
    printf '%s\\n' "\$secret" >"$cs/secrets/\$account"
    [[ -z \$user ]] || printf '%s\\n' "\$user" >>"$cs/secrets/\$account"
    exit 0
  fi
fi
case "\${1:-}" in search) exit 0 ;; lookup) exit 1 ;; esac
exit 1
SH
  csr() { env -i HOME="$home" PATH="$shell_start_path" LANG=C.UTF-8 XDG_RUNTIME_DIR="$rt_dir" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" XDG_DATA_HOME="$home/.local/share" VGS_TUI_LIB="$cs/confirmation-fixture.sh" node "$tree/shell/plugins/vgs.google-drive/bin/google-drive" "$@" >>"$SHOT_DIR/googledrive-$m-runner.log" 2>>"$SHOT_DIR/googledrive-$m-runner.err"; }
  cs_route() { env -i HOME="$home" PATH="$shell_start_path" LANG=C.UTF-8 XDG_RUNTIME_DIR="$rt_dir" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" XDG_DATA_HOME="$home/.local/share" node "$tree/shell/plugins/vgs.google-drive/bin/google-drive" status | "$host_node" -e 'const s=JSON.parse(require("fs").readFileSync(0,"utf8")); console.log(String(s.twoWaySync));'; }
  cs_setting() {
    expect "Google Drive Settings opens for its mode" ok ipc shell summon "$settings_kind" vgs.settings '{}'
    expect_poll "Google Drive Settings maps for its mode" 1 settings_count
    expect "Google Drive opens its actual Settings page" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.google-drive
    expect "Google Drive Settings writes the selected mode" ok ipc smoke invokeInstanceArgs window vgs.settings writeSetting "{\"args\":[\"vgs.google-drive\",\"twoWaySync\",$1]}"
    expect_poll "Google Drive service receives its Settings mode" "$1" ipc smoke readInstance service vgs.google-drive twoWaySync
    expect_poll "Google Drive runner mirrors its Settings mode" "$1" cs_route
    printf 'Settings/Google Drive twoWaySync=%s runner-mirror=%s\n' "$1" "$(cs_route)" >>"$SHOT_DIR/googledrive-$m-fixture.log"
    settings_close
  }
  # How many paths of the old layout remain, and whether the units under
  # the plugin's own name are installed.
  cs_old_layout() {
    local p left=0 units=absent
    for p in "$home/.config/vgshell/cloud-sync" "$home/.local/state/vgshell/cloud-sync" "$home/.local/share/vgshell/cloud-sync" \
      "$home/.config/systemd/user/vgs-cloud-sync.service" "$home/.config/systemd/user/vgs-cloud-sync.timer" "$cs"/old-secrets/*; do
      [[ -e $p ]] && left=$((left + 1))
    done
    [[ -f $home/.config/systemd/user/vgs-google-drive.service && -f $home/.config/systemd/user/vgs-google-drive.timer ]] && units=installed
    printf '%s %s\n' "$left" "$units"
  }
  cs_keys() {
    local a
    for a in client-id client-secret; do printf 'stand-in\n' >"$cs/secrets/$a"; done
    printf '{"access_token":"x","refresh_token":"y"}\na.person@example.com\n' >"$cs/secrets/token"
  }
  # One pair's Drive folder carries its name and one's does not, so the
  # shots show both forms of a pair's second line.
  cs_pairs() {
    csr pair-add --definition "{\"id\":\"documents\",\"label\":\"Documents\",\"remote\":\"Documents\",\"local\":\"$home/googledrive-$m/Drive/Documents\"}" || fail "googledrive scene: pair documents"
    csr pair-add --definition "{\"id\":\"uploads\",\"label\":\"Agent uploads\",\"remote\":\"VGS/Uploads\",\"local\":\"$home/googledrive-$m/inbox/agent-uploads\"}" || fail "googledrive scene: pair uploads"
  }
  printf 'Return filed.\n' >"$drive/Documents/Taxes/2025 return.pdf"
  printf '# Notes\n' >"$drive/Documents/notes.md"
  printf 'budget\n' >"$drive/Documents/budget.xlsx"
  printf 'report\n' >"$home/googledrive-$m/inbox/agent-uploads/report.md"
  expect "Google Drive is enabled for its images" ok ipc shell setPluginEnabled vgs.google-drive true
  expect "Google Drive's widget is placed for its images" ok ipc shell setPluginPlaced vgs.google-drive true
  if [[ $cs_two_way == true ]]; then cs_setting true; fi
  csr status || fail "googledrive scene: first status"

  local shortcuts_only=false
  if [[ ${page_ids[*]} == "shortcut-copy shortcut-setup" ]]; then
    shortcuts_only=true
    cs_keys
    cs_pairs
    cs_setting false
  else
  # Nothing installed, no folder pair, no key. A tree whose first folder
  # pair installs the hourly sync reads no folder pair; an earlier one
  # reads the hourly sync as not set up.
  if tree_has shell/plugins/vgs.google-drive/manifest.json '"setupGuide"'; then
    cs_shots "$m" 1-first-run no-pairs
  else
    cs_shots "$m" 1-first-run not-set-up
  fi
  # Hourly sync on and two folder pairs, no key or sign-in.
  csr install || fail "googledrive scene: install"
  cs_pairs
  csr run || true
  cs_shots "$m" 2-no-keys authorization-required credential-absent
  # Keys and sign-ins stored, no folder pair.
  cs_keys
  csr pair-remove documents || fail "googledrive scene: remove documents"
  csr pair-remove uploads || fail "googledrive scene: remove uploads"
  csr status || fail "googledrive scene: status without pairs"
  cs_shots "$m" 3-no-pair no-pairs
  # Both pairs synced, nothing to review.
  cs_pairs
  if [[ $cs_two_way == true ]]; then
    expect_poll "the new product starts with default On" true cs_route
    csr run && fail "googledrive scene: uninitialized default On ran successfully"
    cs_shots "$m" 12-default-on initialization-required
    cs_setting false
  fi
  csr run || fail "googledrive scene: first run"
  cs_shots "$m" 4-empty-review idle none
  fi
  if [[ $cs_two_way == true ]]; then
    : >"$cs/link"
    printf 'Contract\n' >"$drive/Documents/Contracts.pdf"
    cp -p "$drive/Documents/Contracts.pdf" "$home/googledrive-$m/Drive/Documents/"
    csr run || fail "googledrive scene: shortcut copy"
    if tree_has shell/plugins/vgs.google-drive/GoogleDriveLogic.js '"shortcut-copy"'; then
      cs_shots "$m" 15-shortcut-copy needs-you
    else
      cs_shots "$m" 15-shortcut-copy idle
    fi
    cs_setting true
    csr run && fail "googledrive scene: setup required"
    cs_shots "$m" 16-shortcut-setup initialization-required
    if [[ $shortcuts_only == true ]]; then return; fi
    cs_setting false
    rm -f -- "$cs/link" "$drive/Documents/Contracts.pdf" "$home/googledrive-$m/Drive/Documents/Contracts.pdf"
    csr run || fail "googledrive scene: shortcut cleared"
  fi
  csr pause || fail "googledrive scene: pause"
  cs_shots "$m" 5-paused paused
  csr resume || fail "googledrive scene: resume"
  # A run held inside its copy.
  rm -f -- "$cs/release"; : >"$cs/block"
  ( csr run ) &
  runner=$!
  cs_shots "$m" 6-syncing running
  : >"$cs/release"
  wait "$runner" || true
  rm -f -- "$cs/block" "$cs/release"
  : >"$cs/fail"
  csr run || true
  cs_shots "$m" 7-error error
  rm -f -- "$cs/fail"
  # Google refuses the stored sign-in; the next run signs in again.
  : >"$cs/refuse"
  csr run || true
  cs_shots "$m" 7-signed-out authorization-required authorization-refused
  rm -f -- "$cs/refuse"
  # Set up, with a change on both sides, a local deletion, a Drive
  # deletion and a Drive rename to a long name to review.
  printf '# Notes, edited here\n' >"$home/googledrive-$m/Drive/Documents/notes.md"
  touch -d '2000-01-01T00:00:00Z' -- "$home/googledrive-$m/Drive/Documents/notes.md"
  rm -f -- "$drive/Documents/budget.xlsx"
  printf '# Notes, edited on Drive\n' >"$drive/Documents/notes.md"
  rm -f -- "${home:?}/googledrive-$m/Drive/Documents/Taxes/2025 return.pdf"
  mv -- "$drive/VGS/Uploads/report.md" "$drive/VGS/Uploads/October-planning-meeting-report-with-every-agent-task-its-owner-and-its-due-date.md"
  csr run || fail "googledrive scene: review run"
  cs_shots "$m" 8-review needs-you
  if [[ $cs_two_way == true ]]; then
    # The retained Off copy history stays copy history when Settings
    # selects On. Only the explicit equal-set action establishes bisync.
    cs_setting true
    csr run && fail "googledrive scene: On reused a copy baseline"
    cs_shots "$m" 13-on-copy-history initialization-required
    local root remote local_root n pair
    for pair in documents uploads; do
      if [[ $pair == documents ]]; then remote="$drive/Documents"; local_root="$home/googledrive-$m/Drive/Documents"
      else remote="$drive/VGS/Uploads"; local_root="$home/googledrive-$m/inbox/agent-uploads"; fi
      for root in "$remote" "$local_root"; do
        printf 'access\n' >"$root/RCLONE_TEST"
        for n in {1..8}; do printf 'neutral %s\n' "$n" >"$root/neutral-$n.txt"; done
      done
    done
    local confirmation="$cs/confirmation"
    mkdir -p -- "$confirmation"
    [[ ! -e $confirmation/gum && ! -L $confirmation/gum ]] || { fail "googledrive scene: fake gum path already occupied"; return; }
    printf '%s\n' 'vgs_tui_confirm() { gum confirm "$2" -- "$1"; }' >"$cs/confirmation-fixture.sh"
    cat >"$confirmation/gum" <<'SH'
#!/usr/bin/env bash
[[ $1 == confirm && $2 == --default=false ]] || exit 2
exit 0
SH
    chmod 755 "$confirmation/gum"
    # The existing device gum stays on the shell's PATH. Only these declared
    # confirmation phases see the scratch answer, scoped to their subshell.
    (
      shell_start_path="$confirmation:$shell_start_path"
      csr initialize --pair documents
    ) || fail "googledrive scene: documents initialization"
    (
      shell_start_path="$confirmation:$shell_start_path"
      csr initialize --pair uploads
    ) || fail "googledrive scene: uploads initialization"
    rm -- "$home/googledrive-$m/Drive/Documents/Taxes/2025 return.pdf"
    rm -- "$drive/Documents/budget.xlsx"
    mv -- "$drive/Documents/notes.md" "$drive/Documents/renamed-notes.md"
    csr run || fail "googledrive scene: initialized ordinary On"
    cs_shots "$m" 14-two-way-recovery needs-you
    cs_setting false
  fi
  # A legal folder as the owner met it (VGS-1727): two dangling shortcuts
  # the download cannot open, and names Drive holds twice, two in copies
  # the user owns that are the same, one in copies the user owns that
  # differ and one in copies a colleague owns. A runner that reads rclone's
  # lines for them ends the pair synced with the files to review; one that
  # does not ends it as a failed sync. The folder's listing gives each
  # copy's size, md5 and owner.
  mkdir -p -- "$drive/Documents/Legal" "$cs/copies/Documents"
  for f in "Power of attorney.pdf" "Trust deed.pdf" "NDA signed.pdf" "Lease 2026.pdf" "Retainer agreement.docx" "Court filing.pdf"; do
    printf '%s\n' "$f" >"$drive/Documents/Legal/$f"
  done
  printf '%s\n' "Legal/Power of attorney.pdf" "Legal/Trust deed.pdf" >"$cs/unreadable"
  printf '%s\n' "Legal/NDA signed.pdf" "Legal/Lease 2026.pdf" "Legal/Retainer agreement.docx" "Legal/Court filing.pdf" >"$cs/doubled"
  node -e '
const copy = (name, md5, size, owner) => ({ Path: name, Name: name, Size: size, MimeType: "application/pdf", ModTime: "2026-09-01T10:00:00Z", IsDir: false, Hashes: { md5 }, Metadata: { owner } });
const me = "a.person@example.com", colleague = "counsel@example.com";
process.stdout.write(JSON.stringify([
  copy("NDA signed.pdf", "1".repeat(32), 1024, me), copy("NDA signed.pdf", "1".repeat(32), 1024, me),
  copy("Lease 2026.pdf", "2".repeat(32), 1024, me), copy("Lease 2026.pdf", "2".repeat(32), 1024, me),
  copy("Retainer agreement.docx", "a".repeat(32), 1024, me), copy("Retainer agreement.docx", "b".repeat(32), 2048, me),
  copy("Court filing.pdf", "3".repeat(32), 1024, colleague), copy("Court filing.pdf", "3".repeat(32), 1024, colleague)
]));' >"$cs/copies/Documents/Legal.json"
  csr run || true
  if tree_has shell/plugins/vgs.google-drive/bin/google-drive '"unreadable-on-drive"'; then
    cs_shots "$m" 8-unreadable needs-you
  else
    cs_shots "$m" 8-unreadable error
  fi
  # The user fixed two of them in Google Drive: one shortcut opens its file
  # again, and the two retainer copies are now the same. One file still
  # needs the user, and eight notes need nothing (VGS-1745).
  printf '%s\n' "Legal/Power of attorney.pdf" >"$cs/unreadable"
  node -e '
const copies = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
for (const c of copies) if (c.Name === "Retainer agreement.docx") { c.Hashes.md5 = "a".repeat(32); c.Size = 1024; }
process.stdout.write(JSON.stringify(copies));' "$cs/copies/Documents/Legal.json" >"$cs/copies/Documents/Legal.json.new" && mv -- "$cs/copies/Documents/Legal.json.new" "$cs/copies/Documents/Legal.json"
  csr run || true
  if tree_has shell/plugins/vgs.google-drive/bin/google-drive '"unreadable-on-drive"'; then
    cs_shots "$m" 8-one-needs needs-you
  else
    cs_shots "$m" 8-one-needs error
  fi
  rm -f -- "$cs/unreadable" "$cs/doubled"
  # The folder pair list cut short, so it is not JSON.
  pairs_file="$home/.config/vgshell/google-drive/pairs.json"
  printf '{"pairs": [{"id": "documents", "label": "Documents", "direction": "pull",' >"$pairs_file"
  csr status || true
  cs_shots "$m" 9-pairs-invalid error pairs-invalid
  csr pairs-reset || fail "googledrive scene: pairs-reset"
  rm -f -- "$cs/secrets/client-id" "$cs/secrets/client-secret" "$cs/secrets/token"
  for a in pull-client-id pull-client-secret pull-token upload-client-id upload-client-secret upload-token; do printf 'old\n' >"$cs/secrets/$a"; done
  printf '{"pairs":[{"id":"documents","label":"Documents","direction":"pull","remote":"Documents","local":"%s"}]}\n' "$home/googledrive-$m/Drive/Documents" >"$pairs_file"
  csr run || true
  cs_shots "$m" 10-migrated authorization-required credential-absent
  # A home in the layout of the plugin's name before the rename, made from
  # what this runner wrote: a paused pair, the hourly units and the three
  # keyring items move under that name while the plugin is off. Its start
  # moves them back and installs the units under its own name, over a
  # systemctl that reads the old service as stopped. The keys go in as
  # files, not through Connect, so the pair records that waited for them
  # go as well: a record left from 10-migrated would still say the pair
  # is not connected.
  cs_keys
  rm -f -- "${home:?}/.local/state/vgshell/google-drive/pairs"/*/state.json
  csr pause || fail "googledrive scene: pause before the rename"
  csr status || fail "googledrive scene: status before the rename"
  expect "Google Drive is off while its home takes the old layout" ok ipc shell setPluginEnabled vgs.google-drive false
  for d in .config .local/state .local/share; do mv -- "$home/$d/vgshell/google-drive" "$home/$d/vgshell/cloud-sync" || fail "googledrive scene: old layout $d"; done
  for u in service timer; do mv -- "$home/.config/systemd/user/vgs-google-drive.$u" "$home/.config/systemd/user/vgs-cloud-sync.$u" || fail "googledrive scene: old $u"; done
  mv -- "$cs/secrets/client-id" "$cs/secrets/client-secret" "$cs/secrets/token" "$cs/old-secrets/" || fail "googledrive scene: old keyring items"
  mv -- "$shim/systemctl" "$cs/systemctl"
  cat >"$shim/systemctl" <<SH
#!/usr/bin/env bash
if [[ \${2:-} == is-active ]]; then "$cs/systemctl" "\$@"; echo inactive; exit 3; fi
exec "$cs/systemctl" "\$@"
SH
  chmod 755 "$shim/systemctl"
  expect "Google Drive is on again over the old layout" ok ipc shell setPluginEnabled vgs.google-drive true
  expect_poll "Google Drive's start moved the old layout" "0 installed" cs_old_layout
  expect_poll "the pause carries over the rename" true cs_code paused
  cs_shots "$m" 11-renamed paused

  rm -f -- "$pairs_file".damaged-* "$home/.config/systemd/user/vgs-google-drive.service" "$home/.config/systemd/user/vgs-google-drive.timer" "$cs"/secrets/*
  # The service watches status.json; its directory stays so the watch holds.
  rm -rf -- "${home:?}/.local/state/vgshell/google-drive/pairs" "${home:?}/.config/vgshell/google-drive"
  rm -f -- "${home:?}/.local/state/vgshell/google-drive/control.json"
  csr status || true
  expect "Google Drive reads its record again after its images" ok ipc vgs.google-drive invoke refresh ""
  expect "Google Drive's widget is unplaced after its images" ok ipc shell setPluginPlaced vgs.google-drive false
  expect "Google Drive is disabled after its images" ok ipc shell setPluginEnabled vgs.google-drive false
  sentinel_restore "$shim/secret-tool"
  rm -f -- "$shim/rclone"
  automations_stand_ins_restore "$cs/systemd"
}
