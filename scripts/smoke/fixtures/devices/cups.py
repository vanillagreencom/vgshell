#!/usr/bin/env python3
"""The sandbox's CUPS: one world file, the lpstat, ipptool and ippfind
stand-ins that read it, and a cups-pk-helper stand-in on the sandbox system
bus that changes it and sends CUPS's D-Bus notifications.

Usage: cups.py helper STATE                 serve org.opensuse.CupsPkHelper.Mechanism
       cups.py signal STATE MEMBER PRINTER  send one org.cups.cupsd.Notifier signal
       cups.py uninstalled SOURCE DEST      copy vgs.printers from SOURCE to DEST
                                            as a computer without CUPS sees it

`uninstalled` writes a copy whose `lpstat` is `vgs-smoke-lpstat`, a
command no PATH holds, in its manifest's requirements and in the CUPS
commands its service and pane read, so a scan reads printing not
installed while the sandbox's lpstat stand-in stays where it is; the
host's lpstat is never reached. It prints `copy=written`.

stand-in.py runs lpstat, ipptool and ippfind, each (STATE, ARGV), for the
stand-ins of those names, after it recorded the call. No part of this file
reaches the host's CUPS, its socket, its helper, polkit, the network or a
printer: the bus is the one DBUS_SYSTEM_BUS_ADDRESS names, the sandbox's,
and every answer comes from STATE/cups.json.

The world, STATE/cups.json; an absent file is a running scheduler with no
printer and no subscription on a network where nothing announces itself:
  {"down": false,             the scheduler is not running
   "printers": [{"name", "info", "uri", "state": "idle"|"printing"|"stopped",
                 "message", "reasons", "accepting",
                 "jobs": [{"id", "name", "owner", "kb"}],  "" for a name and
                              an owner CUPS hides
                 "settings": {"media": {"supported": [...], "default": "",
                              "own": ""}}}],  what ipp/settings.test asks,
                              `own` the queue's default over its driver's
   "default": "",             the default destination's name
   "unreachable": [],         the printer addresses that do not answer
   "found": [{"name", "uri", "pdl"}],  the services that announce themselves
   "searchFailed": false,     ippfind ends as when one did not resolve
   "refuse": false,           every helper method answers NotPrivileged,
                              as polkit does for a refused or dismissed
                              prompt, and changes nothing
   "quiet": false,            the helper changes the world and sends no
                              signal
   "listFault": "",           no-answer, unreadable or timeout on list.test only
   "watchFailed": false,      CUPS refuses a new subscription
   "missingLibrary": false,   the subscription helper cannot load libcups
   "subscriptions": {"next": 1, "live": [], "cancelled": [],
                     "owners": {"<id>": "<user>"}}}

lpstat takes `-r -d` and prints lpstat.c's scheduler and default lines.
ipptool takes the plugin's ipp/ test files by name, with their -d variables,
and prints what ipptool.c writes: the CUPS test report under -t, and under
-c a header row and one row per printer or job. ipp/list.test is the world's
printers, default and jobs, where no printer and no default are an answer
with no row. ipp/settings.test is a printer's settings; a paper size or
two-sided default of the queue's own comes before the driver's under the same
name, which ipptool reports as a failure and prints whole. ipp/online.test
goes to a printer, which answers unless it is unreachable. As in ipptool
2.4.21, a socket path in the URI host is a bad address.

The printers-subscription stand-in gives an id from "next", renews a live
id and moves a cancelled id to "cancelled". A renewal or cancel passes only
for its owner over the domain socket, where cupsd authenticates the peer by
PeerCred: the stock policy's `Require user @OWNER @SYSTEM`. With "down" a
request to the scheduler fails as a refused connection.

ippfind takes the plugin's one search, `TYPE... -T SECONDS --exec PROGRAM
ARG... ;`, and runs PROGRAM for each announced service of a TYPE with
{service_name}, {service_uri} and {txt_pdl} filled in. It ends at once where
the real one listens for SECONDS, with 0 for a match, 1 for none and 2 for a
failed search.

The helper records each call as one JSON line, {"method", "args"}, in
STATE/calls/cups-pk-helper.calls, and prints `helper=ready` once it owns
its name. PrinterAdd makes a stopped queue that refuses jobs, as CUPS
makes one; PrinterSetEnabled and PrinterSetAcceptJobs move it. Each change
sends the signal cupsd's dbus notifier sends for it, on
/org/cups/cupsd/Notifier, with the notifier's arguments (sssusb): text,
printer URI, printer name, printer state, reasons, accepting.
"""

import getpass
import json
import os
import subprocess
import sys

HELPER = "org.opensuse.CupsPkHelper.Mechanism"
NOTIFIER_PATH = "/org/cups/cupsd/Notifier"
NOTIFIER = "org.cups.cupsd.Notifier"
STATES = {"idle": 3, "printing": 4, "stopped": 5}
MISSING = "The printer or class does not exist."


def world_path(state):
    return os.path.join(state, "cups.json")


def load(state):
    path = world_path(state)
    doc = json.load(open(path)) if os.path.exists(path) else {}
    doc.setdefault("down", False)
    doc.setdefault("printers", [])
    doc.setdefault("default", "")
    doc.setdefault("unreachable", [])
    doc.setdefault("found", [])
    doc.setdefault("searchFailed", False)
    doc.setdefault("refuse", False)
    doc.setdefault("quiet", False)
    doc.setdefault("subscriptions", {"next": 1, "live": [], "cancelled": []})
    return doc


def save(state, doc):
    path = world_path(state)
    with open(path + ".next", "w") as out:
        json.dump(doc, out)
    os.replace(path + ".next", path)


def append(path, value):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "a") as out:
        out.write(json.dumps(value) + "\n")


# ---------------------------------------------------------------- lpstat

def lpstat(state, argv):
    if argv != ["-r", "-d"]:
        print(f"stand-in: name=lpstat argv={json.dumps(argv)} reason=unsupported", file=sys.stderr)
        sys.exit(1)
    doc = load(state)
    if doc["down"]:
        print("scheduler is not running")
        return
    print("scheduler is running")
    print(f'system default destination: {doc["default"]}' if doc["default"] else "no system default destination")


# ---------------------------------------------------------------- ippfind

SERVICES = {"ipp": "_ipp._tcp", "ipps": "_ipps._tcp", "lpd": "_printer._tcp"}


def ippfind(state, argv):
    at = argv.index("-T") if "-T" in argv else 0
    if at == 0 or argv[at + 2:at + 3] != ["--exec"] or argv[-1] != ";":
        print(f"stand-in: name=ippfind argv={json.dumps(argv)} reason=unsupported", file=sys.stderr)
        sys.exit(3)
    doc = load(state)
    announced = [s for s in doc["found"] if SERVICES[s["uri"].split(":")[0]] in argv[:at]]
    for service in announced:
        fields = {"{service_name}": service["name"], "{service_uri}": service["uri"], "{txt_pdl}": service.get("pdl", "")}
        subprocess.run([fields.get(word, word) for word in argv[at + 3:-1]], check=True)
    sys.exit(2 if doc["searchFailed"] else 0 if announced else 1)


# ---------------------------------------------------------------- ipptool

def ipptool(state, argv):
    names, positional, rest = {}, [], list(argv)
    while rest:
        word = rest.pop(0)
        if word == "-d" and rest:
            key, _, value = rest.pop(0).partition("=")
            names[key] = value
        elif word == "-T" and rest:
            rest.pop(0)
        elif word in ("-t", "-c"):
            continue
        else:
            positional.append(word)
    if len(positional) != 2:
        print("stand-in: name=ipptool usage=URI FILE", file=sys.stderr)
        sys.exit(1)
    uri, file = positional
    if uri.lower().startswith(("ipp://%2f", "ipp:///")):
        print(f'ipptool: Bad URI "{uri}".', file=sys.stderr)
        sys.exit(1)
    doc = load(state)
    test = os.path.basename(file)
    if test == "online.test":
        online(doc, positional[0])
        return
    if doc["down"]:
        print('ipptool: Unable to connect to "localhost" on port 631 - Connection refused', file=sys.stderr)
        sys.exit(1)
    if test == "list.test":
        fault = doc.get("listFault", "")
        if fault == "no-answer":
            sys.exit('ipptool: Unable to connect to "localhost" on port 631 - Connection refused')
        if fault == "unreadable":
            print("broken table")
            return
        if fault == "timeout":
            # The list runs under the real timeout command. Simulate its exit
            # status without delaying a capture or leaving a process alive.
            sys.exit(137)
        if fault:
            sys.exit("unknown list fault")
        list_tables(doc)
        return
    print(f'"{test}":')
    if test == "settings.test":
        printer_settings(doc, names.get("printer", ""))
        return
    print(f"stand-in: name=ipptool test={test} reason=unknown", file=sys.stderr)
    sys.exit(1)


def subscription(state, argv):
    """The disposable copy's printers-subscription, with no host socket."""
    append(os.path.join(state, "calls", "printers-subscription.calls"), argv)
    socket, seconds, action, identifier, lease = argv
    doc = load(state)
    if doc.get("watchFailed") and action == "create":
        sys.exit("subscription refused")
    if doc.get("missingLibrary"):
        sys.exit("printers-subscription: missing=libcups.so.2")
    if doc["down"] or socket != "/run/cups/cups.sock" or int(seconds) <= 0 or int(lease) <= 0:
        sys.exit("connect failed")
    subs = doc["subscriptions"]
    owners = subs.setdefault("owners", {})
    peer = getpass.getuser()
    sub_id = int(identifier)
    if action == "create" and sub_id == 0:
        sub_id = subs["next"]
        subs["next"] += 1
        subs["live"].append(sub_id)
        owners[str(sub_id)] = peer
        save(state, doc)
        print(sub_id)
        return
    if sub_id not in subs["live"] or owners.get(str(sub_id)) != peer:
        sys.exit("subscription refused")
    if action == "renew":
        return
    if action == "cancel":
        subs["live"].remove(sub_id)
        subs["cancelled"].append(sub_id)
        save(state, doc)
        return
    sys.exit("unknown subscription request")


def attribute_text(value):
    """VALUE as ippAttributeString writes a text value."""
    return "".join("\\" + c if c in '\\"[' else c for c in value)


def csv_row(values):
    """VALUES as print_csv writes a row."""
    cells = [v if not any(c in v for c in ',"\\') else '"' + v.replace("\\", "\\\\").replace('"', '\\"') + '"' for v in values]
    print(",".join(cells))


def target(printer):
    return f"ipp://localhost/printers/{printer['name']}"


def list_tables(doc):
    printers = sorted(doc["printers"], key=lambda p: p["name"].lower())
    csv_row(["printer-name", "printer-info", "printer-state", "printer-state-reasons", "printer-state-message",
             "printer-is-accepting-jobs", "printer-uri-supported", "printer-dns-sd-name", "device-uri"])
    for p in printers:
        paused = ["paused"] if p["state"] == "stopped" else []
        csv_row([p["name"], attribute_text(p.get("info", "")), {"printing": "processing"}.get(p["state"], p["state"]),
                 ",".join(p.get("reasons", []) + paused or ["none"]), attribute_text(p.get("message", "")),
                 "true" if p.get("accepting", True) else "false", target(p), "no-value", attribute_text(p["uri"])])
    csv_row(["printer-name"])
    if doc["default"]:
        csv_row([doc["default"]])
    csv_row(["job-id", "job-name", "job-originating-user-name", "job-printer-uri", "job-state", "job-k-octets"])
    for p in printers:
        for job in p.get("jobs", []):
            csv_row([str(job["id"]), attribute_text(job["name"]), attribute_text(job["owner"]), target(p), "pending", str(job["kb"])])


def online(doc, uri):
    if uri in doc["unreachable"]:
        print(f'ipptool: Unable to connect to "{uri}" on port 631 - No route to host', file=sys.stderr)
        sys.exit(1)
    print('"online.test":')
    report("Ask the printer", True)
    print("        printer-state (enum) = idle")


def printer_settings(doc, uri):
    printer = next((p for p in doc["printers"] if target(p) == uri), None)
    if printer is None:
        report("Get the printer's settings", False)
    settings = printer.get("settings", {})
    # print-color-mode and print-quality have one default, the queue's own
    # where it has one (printers.c, cupsdSetPrinterAttrs).
    repeated = [o for o in ("media", "sides") if settings.get(o, {}).get("own")]
    print("    %-68.68s [%s]" % ("Get the printer's settings", "FAIL" if repeated else "PASS"))
    if repeated:
        print("        RECEIVED: 4096 bytes in response\n        status-code = successful-ok (successful-ok)")
        for option in repeated:
            print(f'        Duplicate "{option}-default" attribute in printer-attributes-tag group')
    for option, setting in settings.items():
        if setting.get("own"):
            print(f"        {option}-default (keyword) = {setting['own']}")
    for option, setting in settings.items():
        if option in repeated or not setting.get("own"):
            print(f"        {option}-default (keyword) = {setting['default']}")
        print(f"        {option}-supported (1setOf keyword) = {','.join(setting['supported'])}")
    sys.exit(1 if repeated else 0)


def report(name, passed):
    print("    %-68.68s [%s]" % (name, "PASS" if passed else "FAIL"))
    if not passed:
        sys.exit(1)


# ---------------------------------------------------------------- the helper

def bus_connection(mainloop=None):
    import dbus
    address = os.environ["DBUS_SYSTEM_BUS_ADDRESS"]
    return dbus.bus.BusConnection(address, mainloop=mainloop) if mainloop is not None else dbus.bus.BusConnection(address)


def notifier_args(doc, name, text):
    import dbus
    printer = next((p for p in doc["printers"] if p["name"] == name), None)
    state = STATES[printer["state"]] if printer else STATES["stopped"]
    accepting = bool(printer and printer.get("accepting", True))
    return [dbus.String(text), dbus.String(f"ipp://localhost/printers/{name}"), dbus.String(name),
            dbus.UInt32(state), dbus.String("none"), dbus.Boolean(accepting)]


def send_signal(bus, member, args):
    import dbus.lowlevel
    message = dbus.lowlevel.SignalMessage(NOTIFIER_PATH, NOTIFIER, member)
    message.append(signature="sssusb", *args)
    bus.send_message(message)


def helper(state):
    import dbus
    import dbus.service
    from dbus.mainloop.glib import DBusGMainLoop
    from gi.repository import GLib

    calls = os.path.join(state, "calls", "cups-pk-helper.calls")
    bus = bus_connection(DBusGMainLoop())

    class NotPrivileged(dbus.DBusException):
        _dbus_error_name = HELPER + ".NotPrivileged"

    def valid_name(name):
        return 0 < len(name) <= 127 and name.isprintable() and not any(c in name for c in " \t/#")

    class Mechanism(dbus.service.Object):
        def begin(self, method, *args):
            append(calls, {"method": method, "args": [a if isinstance(a, (str, bool)) else (list(a) if isinstance(a, (list, dbus.Array)) else int(a)) for a in args]})
            doc = load(state)
            if doc["refuse"]:
                raise NotPrivileged("Not Authorized for action: org.opensuse.cupspkhelper.mechanism." + method)
            return doc

        def changed(self, doc, member, name, text):
            save(state, doc)
            if not doc["quiet"]:
                send_signal(bus, member, notifier_args(doc, name, text))

        @dbus.service.method(HELPER, in_signature="sssss", out_signature="s")
        def PrinterAdd(self, name, uri, ppd, info, location):
            doc = self.begin("PrinterAdd", str(name), str(uri), str(ppd), str(info), str(location))
            if not valid_name(name):
                return f'"{name}" is not a valid printer name.'
            found = next((p for p in doc["printers"] if p["name"].lower() == name.lower()), None)
            if found:
                found["uri"] = str(uri)
                self.changed(doc, "PrinterModified", found["name"], f'Printer "{name}" modified.')
                return ""
            doc["printers"].append({"name": str(name), "info": str(info), "uri": str(uri), "state": "stopped", "message": "", "jobs": [], "accepting": False})
            self.changed(doc, "PrinterAdded", str(name), f'New printer "{name}" added.')
            return ""

        @dbus.service.method(HELPER, in_signature="sb", out_signature="s")
        def PrinterSetEnabled(self, name, enabled):
            doc = self.begin("PrinterSetEnabled", str(name), bool(enabled))
            found = next((p for p in doc["printers"] if p["name"] == name), None)
            if found is None:
                return MISSING
            found["state"] = "idle" if enabled else "stopped"
            self.changed(doc, "PrinterStateChanged", found["name"], "Printer state changed.")
            return ""

        @dbus.service.method(HELPER, in_signature="sbs", out_signature="s")
        def PrinterSetAcceptJobs(self, name, enabled, reason):
            doc = self.begin("PrinterSetAcceptJobs", str(name), bool(enabled), str(reason))
            found = next((p for p in doc["printers"] if p["name"] == name), None)
            if found is None:
                return MISSING
            found["accepting"] = bool(enabled)
            self.changed(doc, "PrinterModified", found["name"], "Printer modified.")
            return ""

        @dbus.service.method(HELPER, in_signature="s", out_signature="s")
        def PrinterSetDefault(self, name):
            doc = self.begin("PrinterSetDefault", str(name))
            if not any(p["name"] == name for p in doc["printers"]):
                return MISSING
            doc["default"] = str(name)
            self.changed(doc, "PrinterModified", str(name), f'Default destination set to "{name}".')
            return ""

        @dbus.service.method(HELPER, in_signature="s", out_signature="s")
        def PrinterDelete(self, name):
            doc = self.begin("PrinterDelete", str(name))
            if not any(p["name"] == name for p in doc["printers"]):
                return MISSING
            doc["printers"] = [p for p in doc["printers"] if p["name"] != name]
            if doc["default"] == name:
                doc["default"] = ""
            self.changed(doc, "PrinterDeleted", str(name), f'Printer "{name}" deleted.')
            return ""

        @dbus.service.method(HELPER, in_signature="ssas", out_signature="s")
        def PrinterAddOptionDefault(self, name, option, values):
            doc = self.begin("PrinterAddOptionDefault", str(name), str(option), [str(v) for v in values])
            found = next((p for p in doc["printers"] if p["name"] == name), None)
            if found is None:
                return MISSING
            found["settings"][str(option)]["own"] = str(values[0])
            self.changed(doc, "PrinterModified", found["name"], f'Printer "{name}" modified.')
            return ""

        @dbus.service.method(HELPER, in_signature="ib", out_signature="s")
        def JobCancelPurge(self, job, purge):
            doc = self.begin("JobCancelPurge", int(job), bool(purge))
            found = next((p for p in doc["printers"] if any(j["id"] == job for j in p.get("jobs", []))), None)
            if found is None:
                return f"Job #{int(job)} does not exist."
            found["jobs"] = [j for j in found["jobs"] if j["id"] != job]
            self.changed(doc, "JobCompleted", found["name"], "Job canceled.")
            return ""

    name = dbus.service.BusName(HELPER, bus, do_not_queue=True)
    Mechanism(bus, "/")
    print("helper=ready", flush=True)
    loop = GLib.MainLoop()
    loop.run()
    del name


def uninstalled(source, dest):
    import shutil
    shutil.copytree(source, dest)
    manifest_path = os.path.join(dest, "manifest.json")
    with open(manifest_path, encoding="utf-8") as manifest_file:
        manifest = json.load(manifest_file)
    requirements = [row for row in manifest["requirements"] if row.get("command") == "lpstat"]
    if len(requirements) != 1:
        print(f"copy=failed file=manifest.json match={len(requirements)}", file=sys.stderr)
        sys.exit(1)
    requirements[0]["command"] = "vgs-smoke-lpstat"
    with open(manifest_path, "w", encoding="utf-8") as manifest_file:
        json.dump(manifest, manifest_file, indent=2)
        manifest_file.write("\n")
    for name, old, new in [
        ("PrintersLogic.js", 'var CUPS_COMMANDS = ["lpstat", "ipptool", "ippfind"];', 'var CUPS_COMMANDS = ["vgs-smoke-lpstat", "ipptool", "ippfind"];'),
    ]:
        path = os.path.join(dest, name)
        text = open(path).read()
        if text.count(old) != 1:
            print(f"copy=failed file={name} match={text.count(old)}", file=sys.stderr)
            sys.exit(1)
        open(path, "w").write(text.replace(old, new))
    print("copy=written")


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "ipptool":
        ipptool(sys.argv[2], json.loads(sys.argv[3]))
        return
    if len(sys.argv) == 8 and sys.argv[1] == "subscription":
        subscription(sys.argv[2], sys.argv[3:])
        return
    if len(sys.argv) == 4 and sys.argv[1] == "uninstalled":
        uninstalled(sys.argv[2], sys.argv[3])
        return
    if len(sys.argv) >= 3 and sys.argv[1] == "helper":
        helper(sys.argv[2])
        return
    if len(sys.argv) == 5 and sys.argv[1] == "signal":
        doc = load(sys.argv[2])
        send_signal(bus_connection(), sys.argv[3], notifier_args(doc, sys.argv[4], "Printer changed."))
        print("signal=sent")
        return
    print("cups: usage=helper STATE | signal STATE MEMBER PRINTER | uninstalled SOURCE DEST", file=sys.stderr)
    sys.exit(2)


if __name__ == "__main__":
    main()
