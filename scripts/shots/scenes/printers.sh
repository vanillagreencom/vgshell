# Sourced by scripts/sandbox-shots.sh.

scene_printers_ships() { ships_plugin vgs.system vgs.printers; }

scene_printers_setup() {
      printers_tree=""
      if devices_ready printers-shot && printers_tree="$(devices_system_tree)"; then
        printers_shot_ready=true
        device_reply systemctl 0 "" is-active --quiet cups.service
      else
        fail "the Printers shots are skipped: their fakes, the device guard or the fakes' system tree failed: ${printers_tree:-unread}"
      fi
}

scene_printers_init() {
  # The System window's Printers section over the CUPS stand-ins
  # (scripts/smoke/fixtures/devices/cups.py): each state is planted in the
  # world and announced with CUPS's notification.
  # The service holds `system`, so the setup makes the fakes' system tree
  # first, as the Bluetooth setup does.
  printers_shot_ready=false
  printers_fault_view=false
  if grep -q "Logic.pageState" "$repo/shell/plugins/vgs.printers/Pane.qml"; then printers_fault_view=true; fi
  # The settings a color printer offers, as ipp/settings.test reads them.
  local settings='"settings": {
    "media": {"supported": ["na_letter_8.5x11in", "iso_a4_210x297mm", "na_legal_8.5x14in"], "default": "na_letter_8.5x11in"},
    "sides": {"supported": ["one-sided", "two-sided-long-edge", "two-sided-short-edge"], "default": "one-sided"},
    "print-color-mode": {"supported": ["auto", "color", "monochrome"], "default": "color"},
    "print-quality": {"supported": ["draft", "normal", "high"], "default": "normal"}}'
  local office='"name": "Office", "info": "Office Printer", "uri": "ipp://office.local/ipp/print"'
  local jobs='{"id": 41, "name": "Quarterly report", "owner": "ana", "kb": 2150}, {"id": 42, "name": "", "owner": "", "kb": 96}'
  printers_office="{$office, \"state\": \"idle\", \"jobs\": [], $settings}"
  printers_office_busy="{$office, \"state\": \"printing\", \"jobs\": [$jobs], $settings}"
  printers_lab='{"name": "Lab", "info": "Lab Printer", "uri": "ipp://lab.local/ipp/print", "state": "idle", "jobs": []}'
  printers_hall_stopped='{"name": "Hall", "info": "Hall Printer", "uri": "usb://Brother/HL-L2350DW?serial=E7", "state": "stopped", "message": "Paper jam", "reasons": ["media-jam-error"], "jobs": []}'
  printers_none='{"down": false, "printers": [], "default": "", "unreachable": [], "found": [], "searchFailed": false, "refuse": false, "quiet": false, "listFault": "", "missingLibrary": false, "watchFailed": false}'
  printers_copy="$home/.config/vgshell/plugins/vgs.printers"
  return 0
}

printers_fault() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else json.dumps(v.get("fault")))'; }
printers_watch() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else json.dumps(v["watch"]))'; }

# printers_rows: each printer's name and line in the list, in its order.
printers_rows() { ipc smoke readInstance window vgs.printers rows | py_reply 'import json,sys; print("; ".join(r["text"] + ": " + r["secondary"] for r in json.load(sys.stdin)))'; }

# printers_found: the names of the found printers not added yet.
printers_found() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else " ".join(f["name"] for f in v["found"]["printers"]))'; }

# printers_value KEY FIELD: FIELD of the published printers status's KEY.
printers_value() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else v[sys.argv[1]][sys.argv[2]])' "$1" "$2"; }

# printers_paper: the paper size the open page shows.
printers_paper() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else " ".join(s["value"] for s in v["settings"]["list"] if s["option"] == "media"))'; }

# printers_jobs: the ids of the waiting jobs the open page lists.
printers_jobs() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else " ".join(str(j["id"]) for j in v["jobs"]))'; }

# printers_call LABEL WANT METHOD ARG...: the pane's METHOD with ARGs
# answers WANT.
printers_call() {
  local args
  args="$(python3 -c 'import json,sys; print(json.dumps({"args": sys.argv[1:]}))' "${@:4}")"
  expect "$1" "$2" ipc smoke invokeInstanceArgs window vgs.printers "$3" "$args"
}

# printers_plant LABEL WORLD MEMBER PRINTER: the world's keys of WORLD set,
# then CUPS's notification MEMBER for PRINTER.
printers_plant() {
  expect "$1: the world changes" world=set cups_world "$2"
  expect "$1: CUPS notifies it" signal=sent cups_signal "$3" "$4"
}

printers_notice() {
  ipc smoke readMatchingDescendant window vgs.printers Callout objectName printers-notice "$1"
}

printers_fault_shot() { # MODE NAME FAULT TEXT
  expect "the list request fails with $2" world=set cups_world "{\"listFault\": \"$2\"}"
  printers_call "Try again reads $2" ok call retry ""
  expect_poll "the Printers section reports $2" '"failed"' printers_cups
  if [[ $printers_fault_view == true ]]; then
    expect_poll "the list distinguishes $2" "\"$3\"" printers_fault
    expect_poll "the notice explains $2" "\"$4\"" printers_notice text
    expect_poll "the notice offers another read for $2" '["Try again"]' printers_notice links
    expect_poll "Add printer is available with $2" true ipc smoke readMatchingDescendant window vgs.printers Button objectName printers-add visible
    expect_poll "the empty state is hidden with $2" false ipc smoke readMatchingDescendant window vgs.printers EmptyState objectName printers-empty visible
  fi
  if [[ $2 != timeout ]]; then take "printers-$1-$2"; fi
}

# Remove one requirement in a disposable plugin copy. Change its lookup
# beside the declaration, as cups_uninstalled_copy does for lpstat.
printers_without() { # TOOL
  python3 - "$repo/shell/plugins/vgs.printers" "$printers_copy" "$1" <<'PY'
import json, pathlib, shutil, sys
source, dest = map(pathlib.Path, sys.argv[1:3])
tool = sys.argv[3]
shutil.copytree(source, dest)
manifest = dest / "manifest.json"
doc = json.loads(manifest.read_text())
for row in doc["requirements"]:
    spec, key = (row, "command") if "command" in row else (row["dbus"], "name")
    if spec[key] == tool:
        spec[key] = "org.opensuse.CupsPkHelper.Missing" if key == "name" else "vgs-smoke-" + tool
        manifest.write_text(json.dumps(doc, indent=2) + "\n")
        for file in ("PrintersLogic.js", "Service.qml"):
            path = dest / file
            path.write_text(path.read_text().replace('"' + tool + '"', '"' + spec[key] + '"'))
        break
else:
    sys.exit("missing requirement")
print("copy=written")
PY
}

printers_extra_shot() { # MODE NAME TOOL
  if [[ -n $3 ]]; then
    expect "the $2 Printers copy is written" copy=written printers_without "$3"
  else
    cp -R -- "$repo/shell/plugins/vgs.printers" "$printers_copy"
  fi
  rescan "a scan reads the $2 Printers copy"
  expect "the $2 Printers copy enables" ok ipc shell setPluginEnabled vgs.printers true
  expect "the $2 Printers section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.printers"}'
  expect_poll "the $2 Printers section reads its list" '"read"' printers_cups
  if [[ $printers_fault_view == true ]]; then
    case "$2" in
      missing-library)
        expect_poll "the CUPS library is missing" '"missing-library"' printers_watch
        expect_poll "the notice names the missing library" '"Printing is damaged on this computer. A part of CUPS, libcups.so.2, is missing. Install CUPS again."' printers_notice text
        expect_poll "the list can be read again" '["Try again"]' printers_notice links ;;
      missing-monitor)
        expect_poll "the list offers its monitor and a new read" '["Install dbus-monitor","Try again"]' printers_notice links ;;
      missing-python|missing-helper)
        local label="Python" action="Install Python"
        if [[ $2 == missing-helper ]]; then
          label="Printer helper"
          action="Install the printer helper"
        fi
        expect_poll "the form names the missing tool" "\"$label\"" ipc smoke readMatchingDescendant window vgs.printers FormRow objectName printers-helper label
        expect_poll "the missing tool offers its install" "\"$action\"" ipc smoke readMatchingDescendant window vgs.printers RowAction objectName printers-helper-install text
        expect_poll "Add requires $3" false ipc smoke readInstance window vgs.printers canAdd
        expect_poll "the empty view is hidden without $3" false ipc smoke readMatchingDescendant window vgs.printers EmptyState objectName printers-empty visible ;;
      watch-failed)
        expect_poll "CUPS refused the subscription" '"ended"' printers_watch
        expect_poll "the notice explains the stopped updates" '"This list does not update by itself at the moment. Try again to see changes."' printers_notice text
        expect_poll "the printer stays on the list" "Lab Printer: Ready" printers_rows
        expect_poll "the list can be read again" '["Try again"]' printers_notice links ;;
    esac
  fi
  park_pointer
  take "printers-$1-$2"
  expect "the System window hides after $2" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after $2" hidden system_shown
  expect "the $2 Printers copy disables" ok ipc shell setPluginEnabled vgs.printers false
  rm -rf -- "${printers_copy:?}"
  rescan "a scan drops the $2 Printers copy"
}

scene_printers() { # MODE
  [[ $printers_shot_ready == true ]] || return 0
  expect "the printers world starts empty" world=set cups_world "$printers_none"
  rescan "a scan reads the printer helper on the sandbox's bus for the Printers shots"
  expect "enabling vgs.system for the Printers shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "enabling vgs.printers for its shots is allowed" ok ipc shell setPluginEnabled vgs.printers true
  expect "the Printers section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.printers"}'
  expect_poll "the Printers section lists no printer" "" printers_rows
  expect_poll "the Printers watcher is ready for CUPS's notifications" '"ready"' printers_watch
  park_pointer
  if [[ $printers_fault_view == true ]]; then
    expect_poll "the empty list offers Add printer" '"Add printer"' ipc smoke readMatchingDescendant window vgs.printers EmptyState objectName printers-empty actionText
  fi
  take "printers-$1-empty"
  printers_plant "two printers" "{\"printers\": [$printers_office, $printers_lab], \"default\": \"Office\"}" PrinterAdded Lab
  expect_poll "the Printers section lists two printers" "Lab Printer: Ready; Office Printer: Ready" printers_rows
  if [[ $printers_fault_view == true ]]; then
    expect_poll "the list offers Add printer" true ipc smoke readMatchingDescendant window vgs.printers Button objectName printers-add visible
  fi
  take "printers-$1-two"
  printers_plant "a busy, a stopped and an unreachable printer" "{\"printers\": [$printers_office_busy, $printers_lab, $printers_hall_stopped], \"unreachable\": [\"ipp://lab.local/ipp/print\"]}" JobCreated Office
  printers_call "Try again asks each printer" ok call retry ""
  expect_poll "each printer reads its own state" "Hall Printer: Stopped: Paper jam; Lab Printer: Offline; Office Printer: Printing · 2 jobs" printers_rows
  take "printers-$1-states"
  printers_call "a printer's page opens" "" openPrinter Office
  expect_poll "the page reads the printer's settings" read printers_value settings state
  take "printers-$1-page"
  printers_call "Paper size asks for A4" ok change option '{"name": "Office", "option": "media", "value": "iso_a4_210x297mm"}'
  expect_poll "the change of the paper size ends" done printers_value op phase
  expect_poll "the page reads the queue's own paper size" iso_a4_210x297mm printers_paper
  printers_call "Cancel job asks for the second job" ok change cancel 42
  expect_poll "the cancel ends" done printers_value op phase
  expect_poll "the canceled job leaves the page" 41 printers_jobs
  expect "the prompt is refused from here" world=set cups_world '{"refuse": true}'
  printers_call "Set as default asks for permission" ok change default Lab
  expect_poll "a refused change ends" refused printers_value op problem
  take "printers-$1-refused"
  printers_call "Remove asks first" ok choose Office remove
  take "printers-$1-remove"
  printers_plant "a printer that goes" "{\"printers\": [$printers_lab], \"default\": \"\", \"unreachable\": [], \"refuse\": false}" PrinterDeleted Office
  expect_poll "its page returns to the list" '""' ipc smoke readInstance window vgs.printers place
  printers_call "Add printer opens and searches" "" openAdd
  expect_poll "the search finds nothing" found printers_value found state
  # Add printer opens with the keyboard on its address field, whose ring a
  # shot refuses; no later step of the view moves the focus again.
  expect "the System window's root takes the focus for Add printer" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "printers-$1-add-none"
  expect "two printers announce themselves" world=set cups_world '{"found": [{"name": "Hall Printer", "uri": "ipp://hall.local:631/ipp/print", "pdl": "application/pdf,image/urf"}, {"name": "Hall Printer", "uri": "ipps://hall.local:443/ipp/print", "pdl": "application/pdf"}, {"name": "LaserJet 1020", "uri": "lpd://laser.local:515/", "pdl": ""}]}'
  printers_call "Search again answers ok" ok find
  expect_poll "the search lists each printer once" "Hall Printer LaserJet 1020" printers_found
  printers_call "an address of another scheme is refused" "refused: address=scheme" addAddress lpd://hall.local/queue
  take "printers-$1-add"
  printers_call "Try again asks the printer that is back" ok call retry ""
  printers_call "a found printer is added" ok change add "Hall Printer"
  expect_poll "the added printer is listed and ready" "Hall Printer: Ready; Lab Printer: Ready" printers_rows
  device_reply systemctl 3 "" is-active --quiet cups.service
  device_reply systemctl 3 "" is-active --quiet cups.socket
  device_reply systemctl 0 loaded show --property=LoadState --value cups.service
  expect "the printing service stops" world=set cups_world '{"down": true}'
  printers_call "Try again reads a stopped service" ok call retry ""
  expect_poll "the read that finds it off asks for the step again" '"needed"' ipc smoke readInstance service vgs.printers step
  expect_poll "the Printers section reads printing off" '"down"' printers_cups
  if [[ $printers_fault_view == true ]]; then
    expect_poll "the notice names the stopped service" '"The printing service is stopped."' printers_notice text
    expect_poll "the notice offers the printing step" '["Turn on printing","Try again"]' printers_notice links
    expect_poll "Add needs a running service" false ipc smoke readInstance window vgs.printers canAdd
  fi
  take "printers-$1-off"
  device_reply systemctl 0 "" is-active --quiet cups.service
  expect "the printing service runs again" world=set cups_world '{"down": false}'
  printers_call "the service reads again" ok call retry ""
  expect_poll "the list returns" '"read"' printers_cups
  printers_fault_shot "$1" no-answer no-answer "The printing service did not answer. Try again, or restart the computer if this stays."
  printers_fault_shot "$1" unreadable unreadable "The printing service answered, but VGS could not read its list. Try again."
  printers_fault_shot "$1" timeout no-answer "The printing service did not answer. Try again, or restart the computer if this stays."
  expect "the list answers again" world=set cups_world '{"listFault": ""}'
  printers_call "Try again reads the restored list" ok call retry ""
  expect_poll "the restored list is readable" '"read"' printers_cups
  expect "the System window hides after the Printers shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Printers shots" hidden system_shown
  expect "disabling vgs.printers after its shots is allowed" ok ipc shell setPluginEnabled vgs.printers false
  # Printing not installed: the copy whose lpstat no PATH holds.
  rm -rf -- "${printers_copy:?}"
  expect "the not-installed Printers copy is written" copy=written cups_uninstalled_copy "$printers_copy"
  rescan "a scan reads the not-installed Printers copy"
  expect "enabling the not-installed Printers copy is allowed" ok ipc shell setPluginEnabled vgs.printers true
  expect "the not-installed Printers section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.printers"}'
  expect_poll "the not-installed Printers section reads printing not installed" '"missing"' printers_cups
  park_pointer
  if [[ $printers_fault_view == true ]]; then
    expect_poll "the notice offers to install printing" '["Install printing"]' printers_notice links
    expect_poll "Add needs printing" false ipc smoke readInstance window vgs.printers canAdd
  fi
  take "printers-$1-uninstalled"
  expect "the System window hides after the not-installed shot" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the not-installed shot" hidden system_shown
  expect "disabling the not-installed Printers copy is allowed" ok ipc shell setPluginEnabled vgs.printers false
  rm -rf -- "${printers_copy:?}"
  rescan "a scan drops the not-installed Printers copy"
  expect "the printers world is empty again" world=set cups_world "$printers_none"
  printers_extra_shot "$1" missing-helper org.opensuse.CupsPkHelper.Mechanism
  printers_extra_shot "$1" missing-python python3
  printers_extra_shot "$1" missing-monitor dbus-monitor
  expect "the CUPS library is unavailable" world=set cups_world '{"missingLibrary": true}'
  printers_extra_shot "$1" missing-library ""
  expect "the CUPS library returns and the next subscription fails" world=set cups_world "{\"missingLibrary\": false, \"watchFailed\": true, \"printers\": [$printers_lab]}"
  printers_extra_shot "$1" watch-failed ""
  expect "the printers world is reset after the last shot" world=set cups_world "$printers_none"
}
