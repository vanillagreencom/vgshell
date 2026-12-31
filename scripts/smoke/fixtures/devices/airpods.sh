# Sourced by the Bluetooth row and the airpods scene, after devices.sh: the
# sandbox's AirPods. Only these two need them, so the functions stand here
# and not in devices.sh, whose top level is an input of every row.

# airpods_up: starts the AirPods behind a socket file, and replaces the
# sandbox copy of vgs.bluetooth's airpods.py with a script that runs the
# shipped one against that file (airpods.py beside this one). A caller
# rescans after it, since the shell runs the plugin from the scan's
# snapshot. Both stay for the rest of the run, so no later row's copy opens
# a Bluetooth socket. A tree with no airpods.py keeps its plugin as it is.
# Like every spawn, it runs in the caller's own shell.
airpods_up() {
  local helper="$repo/shell/plugins/vgs.bluetooth/airpods.py" shipped="$devices_dir/airpods-shipped.py"
  [[ -f $helper && ! -e $shipped ]] || return 0
  [[ $repo == "$sandbox/repo" && ! -L $repo && ! -L $helper ]] || return 1
  spawn "$devices_dir/airpods.log" "${shell_env[@]}" python3 "$devices_fixtures/airpods.py" "$rt_dir/airpods.sock" serve
  for _ in $(seq 1 50); do grep -qx 'airpods=ready' "$devices_dir/airpods.log" && break; sleep 0.1; done
  grep -qx 'airpods=ready' "$devices_dir/airpods.log" || return 1
  cp -- "$helper" "$shipped" || return 1
  python3 - "$devices_dir/airpods-link.py" "$devices_fixtures/airpods.py" "$rt_dir/airpods.sock" "$shipped" <<'PY' || return 1
import pathlib, sys
target, fixture, socket, shipped = sys.argv[1:]
pathlib.Path(target).write_text(f"""import os, runpy, sys
if os.environ.get("VGS_TEST_RUN") != "1":
    sys.exit("AirPods fixture outside test run")
sys.argv[:1] = [{fixture!r}, {socket!r}, "link", {shipped!r}]
runpy.run_path(sys.argv[0], run_name="__main__")
""")
PY
  mv -T -- "$devices_dir/airpods-link.py" "$helper"
}
# airpods VERB ARG...: one of the fixture's verbs, its answer on stdout.
airpods() { python3 "$devices_fixtures/airpods.py" "$rt_dir/airpods.sock" "$@"; }
# airpods_add MAC NAME PRODUCT: paired, connected AirPods of the four-digit
# product id PRODUCT on the planted adapter, as BlueZ lists them.
airpods_add() { # MAC NAME PRODUCT
  bluez add-device "$1" "$2" >/dev/null &&
    bluez update "$bluez_adapter_path/dev_${1//:/_}" org.bluez.Device1 \
      "{\"Modalias\": \"bluetooth:v004Cp$3dB087\", \"Icon\": \"audio-headphones\", \"Paired\": true, \"Connected\": true}"
}
