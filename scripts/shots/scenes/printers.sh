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
  printers_office='{"name": "Office", "uri": "ipp://office.local/ipp/print", "state": "idle", "message": "", "jobs": 0, "accepting": true}'
  printers_lab='{"name": "Lab", "uri": "ipp://lab.local/ipp/print", "state": "idle", "message": "", "jobs": 0, "accepting": true}'
  printers_office_busy='{"name": "Office", "uri": "ipp://office.local/ipp/print", "state": "printing", "message": "", "jobs": 2, "accepting": true}'
  printers_lab_stopped='{"name": "Lab", "uri": "ipp://lab.local/ipp/print", "state": "stopped", "message": "Paper jam", "jobs": 0, "accepting": true}'
  printers_copy="$home/.config/vgshell/plugins/vgs.printers"
  return 0
}

printers_watch() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else json.dumps(v["watch"]))'; }

printers_count() { ipc smoke readInstance window vgs.printers printers | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }

printers_found() { ipc smoke readInstance window vgs.printers foundList | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }

printers_state() { ipc smoke readInstance window vgs.printers printers | py_reply 'import json,sys; print(" ".join(p["state"] for p in json.load(sys.stdin)))'; }

# printers_plant LABEL WORLD MEMBER PRINTER: the world's keys of WORLD set,
# then CUPS's notification MEMBER for PRINTER.
printers_plant() {
  expect "$1: the world changes" world=set cups_world "$2"
  expect "$1: CUPS notifies it" signal=sent cups_signal "$3" "$4"
}

scene_printers() { # MODE
  [[ $printers_shot_ready == true ]] || return 0
  expect "the printers world starts empty" world=set cups_world '{"down": false, "printers": [], "default": "", "devices": [], "refuse": false, "quiet": false}'
  rescan "a scan reads the printer helper on the sandbox's bus for the Printers shots"
  expect "enabling vgs.system for the Printers shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "enabling vgs.printers for its shots is allowed" ok ipc shell setPluginEnabled vgs.printers true
  expect "the Printers section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.printers"}'
  expect_poll "the Printers section lists no printer" 0 printers_count
  expect_poll "the Printers watcher is ready for CUPS's notifications" '"ready"' printers_watch
  park_pointer
  take "printers-$1-empty"
  printers_plant "one printer" "{\"printers\": [$printers_office]}" PrinterAdded Office
  expect_poll "the Printers section lists one printer" 1 printers_count
  take "printers-$1-one"
  printers_plant "two printers" "{\"printers\": [$printers_office, $printers_lab], \"default\": \"Lab\"}" PrinterAdded Lab
  expect_poll "the Printers section lists two printers" 2 printers_count
  take "printers-$1-two"
  printers_plant "a busy printer" "{\"printers\": [$printers_office_busy, $printers_lab]}" JobCreated Office
  expect_poll "Office reads busy" "idle printing" printers_state
  take "printers-$1-busy"
  printers_plant "a stopped printer" "{\"printers\": [$printers_office, $printers_lab_stopped]}" PrinterStateChanged Lab
  expect_poll "Lab reads stopped" "stopped idle" printers_state
  take "printers-$1-error"
  printers_plant "printers ready again" "{\"printers\": [$printers_office, $printers_lab], \"devices\": [{\"class\": \"network\", \"info\": \"Hall Printer\", \"make\": \"HP LaserJet\", \"uri\": \"ipp://hall.local:631/ipp/print\"}, {\"class\": \"direct\", \"info\": \"Brother HL-L2350DW\", \"make\": \"Brother HL-L2350DW\", \"uri\": \"usb://Brother/HL-L2350DW?serial=E7\"}]}" PrinterStateChanged Lab
  expect "Find printers answers ok" ok ipc smoke invokeInstanceArgs window vgs.printers find '{"args": []}'
  expect_poll "the Printers section lists the found devices" 2 printers_found
  expect "an address of another scheme is refused" "refused: address=scheme" ipc smoke invokeInstanceArgs window vgs.printers addAddress '{"args": ["lpd://hall.local/queue"]}'
  take "printers-$1-add"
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
  take "printers-$1-uninstalled"
  expect "the System window hides after the not-installed shot" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the not-installed shot" hidden system_shown
  expect "disabling the not-installed Printers copy is allowed" ok ipc shell setPluginEnabled vgs.printers false
  rm -rf -- "${printers_copy:?}"
  rescan "a scan drops the not-installed Printers copy"
  expect "the printers world is empty again" world=set cups_world '{"printers": [], "default": "", "devices": []}'
}
