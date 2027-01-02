#!/usr/bin/python3 -I
"""Own the disk enrollment and greetd handoff for the closed system step."""

import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import stat
import subprocess
import sys
import tempfile
import time
import uuid


TAG = "vgs-unattended-restart"
RECORD_DIR = Path("/var/lib/vgshell/system")
RECORD = RECORD_DIR / "unattended-restart.json"
GREETER_DIR = Path("/etc/systemd/system/greetd.service.d")
GREETER_CONFIG = Path("/etc/greetd/vgshell.toml")
CONSUMED = Path("/run/vgs-unattended-restart-consumed")
READING = Path("/run/vgs-unattended-restart.status")
LOGIN_CONFIG = Path("/run/vgs-unattended-restart.toml")
ENV = {"PATH": "/usr/bin", "LC_ALL": "C"}
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
NAME = re.compile(r"[a-zA-Z0-9_-]+")
NUMBER = re.compile(r"[0-9]{1,2}")
HASH = re.compile(r"[0-9a-f]{64}")
OVERLAY_TEXT = "You started the computer from a snapshot. Restart it without choosing a snapshot to change this."
REPAIR_REASONS = {
    "enrollment-commit-unverified": "VGS could not verify that the new disk key was saved. Ask your administrator to check whether the disk has the new key.",
    "enrollment-ownership-uncertain": "VGS cannot tell which disk key belongs to VGS. Ask your administrator to check who added the keys.",
    "enrollment-revocation-unverified": "VGS could not verify that the disk key was removed. Ask your administrator to check whether the automatic startup key remains.",
    "incomplete-operation": "VGS could not finish the disk key change. It could not tell why. Ask your administrator to check whether the change took effect.",
    "journal-invalid": "The record of the disk key change is invalid. Ask your administrator to compare it with the keys on the disk.",
    "luks-header-changed": "The disk encryption settings changed during the check. Ask your administrator to check what changed.",
    "unmarked-key": "The disk key has no VGS mark. Ask your administrator to check which setup added it.",
}
CHECK_PASSWORD = "Make sure your disk password works before restarting."


class Refusal(Exception):
    pass


def require(condition, reason):
    if not condition:
        raise Refusal(reason)


def run(*args, data=None, prompt=False, deadline=None):
    timeout = None if deadline is None else deadline - time.monotonic()
    require(timeout is None or timeout > 0, "header-read-timeout")
    result = subprocess.run(
        args, input=data, env=ENV, check=False, timeout=timeout,
        stdin=None if prompt or data is not None else subprocess.DEVNULL,
        stdout=subprocess.DEVNULL if prompt else subprocess.PIPE,
        stderr=None if prompt else subprocess.DEVNULL,
    )
    require(result.returncode == 0, f"{Path(args[0]).name}-failed")
    return result.stdout


def exists(path):
    return os.path.lexists(path)


def trusted(path):
    for part in (path, *path.parents):
        info = part.lstat()
        require(info.st_uid == 0 and not info.st_mode & 0o022
                and not stat.S_ISLNK(info.st_mode), "untrusted-file")


def read(path):
    trusted(path)
    require(path.is_file(), "file-not-regular")
    return path.read_bytes()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def sync_dir(path):
    # io.open refuses a directory descriptor, so keep the raw one.
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def atomic(path, mode, writer):
    trusted(path.parent)
    fd, temp = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "wb") as handle:
            os.fchmod(handle.fileno(), mode)
            writer(handle)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp, path)
        sync_dir(path.parent)
    finally:
        with contextlib.suppress(FileNotFoundError):
            os.unlink(temp)


def put(path, data, mode=0o644):
    atomic(path, mode, lambda handle: handle.write(data))


def remove(path):
    path.unlink()
    sync_dir(path.parent)


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode()


def load():
    try:
        raw = read(RECORD)
    except FileNotFoundError:
        return None
    rec = json.loads(raw)
    require(type(rec["uid"]) is int and rec["uid"] > 0
            and UUID.fullmatch(rec["uuid"]) and NAME.fullmatch(rec["name"])
            and NUMBER.fullmatch(rec["recovery"]) and HASH.fullmatch(rec["recovery_keyslot"])
            and rec["phase"] in {"enrolling", "armed", "disarming"}
            and re.fullmatch(r"[0-9a-f]{32}", rec["generation"]), "journal-invalid")
    if rec["phase"] != "enrolling" or "slot" in rec:
        require(NUMBER.fullmatch(rec["slot"]) and NUMBER.fullmatch(rec["token"])
                and rec["slot"] != rec["recovery"]
                and HASH.fullmatch(rec["token_orig"]) and HASH.fullmatch(rec["tpm_keyslot"]),
                "journal-invalid")
    if rec["phase"] == "armed":
        require(NAME.fullmatch(rec["user"]) and HASH.fullmatch(rec["greeter"]), "journal-invalid")
    return rec


def save(rec, phase):
    rec["phase"] = phase
    put(RECORD, encode(rec))


@contextlib.contextmanager
def transaction(*, system=False):
    # Share the directory lock with the greeter system step. A login during
    # an attended change goes straight to the password prompt.
    for path in (RECORD_DIR.parent, RECORD_DIR):
        if system and not exists(path):
            path.mkdir(mode=0o755)
        trusted(path)
    directory = os.open(RECORD_DIR, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(directory, fcntl.LOCK_EX | (0 if system else fcntl.LOCK_NB))
        yield
    finally:
        os.close(directory)


def normal_root(prefix="", *, deadline=None):
    # Limine's snapshot menu mounts an overlay over /sysroot. Its writes
    # disappear at the next boot. Check before consent and again under lock.
    fstype = run(f"{prefix}/usr/bin/findmnt", "-rn", "--mountpoint", "/", "-o", "FSTYPE",
                 deadline=deadline).decode().strip()
    require(fstype, "root-mapping-unsupported")
    if fstype == "overlay":
        raise Refusal("overlay-root")


def supported(root):
    tpm = root / "sys/class/tpm/tpm0/tpm_version_major"
    return ((root / "sys/firmware/efi").is_dir() and tpm.is_file()
            and tpm.read_text().strip() == "2" and (root / "etc/mkinitcpio.conf").is_file())


def clear_reading():
    trusted(READING.parent)
    READING.unlink(missing_ok=True)


def publish(word):
    # A missing advisory reading must never change the login decision.
    try:
        put(READING, f"{word}\n".encode(), 0o644)
    except (Refusal, OSError):
        print(f"{TAG}: status-unavailable", file=sys.stderr)


def status(prefix, uid):
    unreadable = False
    try:
        normal_root(prefix)
    except Refusal as problem:
        if str(problem) == "overlay-root":
            return "denied overlay-root"
        unreadable = True
    except OSError:
        unreadable = True
    # An unsupported boot setup shows no fault, so judge it before an
    # unreadable root. Only a supported one reports that reading.
    if prefix:
        if not supported(Path(prefix)):
            return "absent boot-setup-unsupported"
        return "unknown root-unreadable" if unreadable else "unknown boot-setup-unverified"
    # The wrapper and attended transactions alone can inspect the header.
    rec = load()
    if rec is None and (not Path("/sys/firmware/efi").is_dir() or not Path("/etc/mkinitcpio.conf").is_file()):
        return "absent boot-setup-unsupported"
    if unreadable:
        return "unknown root-unreadable"
    if rec is not None:
        if rec["uid"] != uid:
            return "denied other-account"
        if rec["phase"] != "armed":
            return "unknown reconcile"
    try:
        word = read(READING)
        require(stat.S_IMODE(READING.stat().st_mode) == 0o644, "status-untrusted")
    except (OSError, Refusal):
        return "unknown status-unavailable"
    if word == b"on\n" and rec is not None:
        return "ready armed"
    if word == b"off\n":
        return "needed off"
    if word == b"leftover\n":
        return "ready leftover"
    return "unknown status-unavailable"


def cmdline(words):
    uuids = [word.removeprefix("rd.luks.uuid=") for word in words
             if word.startswith("rd.luks.uuid=")]
    names = [word.removeprefix("rd.luks.name=") for word in words
             if word.startswith("rd.luks.name=")]
    other = [word for word in words if word.startswith(("rd.luks", "luks", "cryptdevice=", "cryptkey="))
             and not word.startswith(("rd.luks.uuid=", "rd.luks.name="))]
    # systemd-cryptsetup-generator v262 parses rd.luks.name=UUID=name
    # as a disk declaration too, even without a separate rd.luks.uuid.
    require(not other and len(uuids) <= 1 and len(names) <= 1 and (uuids or names),
            "boot-arguments-unsupported")
    if names:
        identity, separator, name = names[0].partition("=")
        require(separator and NAME.fullmatch(name) and (not uuids or uuids[0] == identity),
                "boot-arguments-unsupported")
    else:
        identity = uuids[0]
        name = f"luks-{identity}"
    require(UUID.fullmatch(identity), "boot-arguments-unsupported")
    return identity, name


def root_mapping(*, deadline=None):
    normal_root(deadline=deadline)
    identity, name = cmdline(shlex.split(Path("/proc/cmdline").read_text()))
    source = run("findmnt", "-rn", "--mountpoint", "/", "-o", "SOURCE", deadline=deadline).decode().strip()
    mapper = Path("/dev/mapper") / name
    mapped = mapper.resolve(strict=True)
    require(Path(source.split("[", 1)[0]).resolve(strict=True) == mapped, "root-mapping-unsupported")
    device = (Path("/dev/disk/by-uuid") / identity).resolve(strict=True)
    block = Path("/sys/class/block") / mapped.name
    # libcryptsetup's dm_prepare_uuid identifies a LUKS2 mapping, including
    # its name. A cloned disk can also own the by-uuid link.
    dm_uuid = (block / "dm/uuid").read_text().strip()
    require(dm_uuid == f"CRYPT-LUKS2-{identity.replace('-', '')}-{name}", "root-mapping-unsupported")
    slaves = list((block / "slaves").iterdir())
    require(len(slaves) == 1 and slaves[0].name == device.name
            and stat.S_ISBLK(device.stat().st_mode), "root-mapping-unsupported")
    require(run("cryptsetup", "luksUUID", device, deadline=deadline).decode().strip() == identity, "wrong-disk")
    return identity, name, device


def header(device, *, deadline=None):
    # The caller only emits a stable refusal, never subprocess output or JSON.
    value = json.loads(run("cryptsetup", "luksDump", "--dump-json-metadata", device, deadline=deadline))
    require(isinstance(value["keyslots"], dict) and isinstance(value["tokens"], dict),
            "luks2-header-unreadable")
    return value


def recovery_slot(metadata):
    slots = metadata["keyslots"]
    require(len(slots) == 1 and not metadata["tokens"], "foreign-unlock-policy")
    slot, info = next(iter(slots.items()))
    require(NUMBER.fullmatch(slot) and info["type"] == "luks2", "recovery-slot-unverified")
    return slot


def verify_passphrase(device, slot):
    # This is also required for Off, independent of the system's sudo policy.
    try:
        run("cryptsetup", "open", "--type", "luks2", "--disable-external-tokens", "--tries", "1",
            "--test-passphrase", "--key-slot", slot, device, prompt=True)
    except (Refusal, OSError, KeyboardInterrupt):
        raise Refusal("recovery-check-failed") from None


def eligible(uid):
    passwd = Path("/etc/passwd").read_text().splitlines()
    local = [line.split(":") for line in passwd if line.split(":")[2] == str(uid)]
    require(len(local) == 1 and uid >= 1000 and uid != 65534, "account-unsupported")
    user = local[0][0]
    require(re.fullmatch(r"[a-z_][a-z0-9_-]*", user)
            and local[0][6] in {"/bin/bash", "/usr/bin/bash", "/bin/zsh", "/usr/bin/zsh", "/usr/bin/fish"},
            "account-unsupported")
    if os.geteuid() == 0:
        shadow = Path("/etc/shadow").read_text().splitlines()
        credentials = [line.split(":") for line in shadow if line.split(":", 1)[0] == user]
        require(len(credentials) == 1 and credentials[0][1].startswith("$"), "account-locked")
    trusted(Path("/usr/bin/start-hyprland"))
    return user


def greeter_base(uid):
    import tomllib

    source = read(GREETER_CONFIG)
    config = tomllib.loads(source.decode())
    require("initial_session" not in config and "default_session" in config
            and config["general"]["service"] == "vgs-greeter", "greeter-unsupported")
    ownership = dict(line.split("=", 1) for line in read(RECORD_DIR / "greeter").decode().splitlines())
    unit = read(GREETER_DIR / "vgs.conf")
    wrapper = f"ExecStart=/usr/bin/python3 -I {Path(__file__).resolve()} greetd ".encode()
    require(ownership.get("uid") == str(uid) and digest(source) == ownership.get("config")
            and digest(unit) == ownership.get("dropin")
            and any(line.startswith(wrapper) for line in unit.splitlines()), "greeter-foreign")
    require(Path("/etc/systemd/system/display-manager.service").resolve()
            == Path("/usr/lib/systemd/system/greetd.service"), "greeter-unsupported")
    return source


def replace_token(device, token_id, token):
    run("cryptsetup", "token", "import", "--token-replace", "--token-id", token_id,
        "--json-file", "-", device, data=encode(token))
    run("sync", device)
    require(header(device)["tokens"].get(token_id) == token, "enrollment-commit-unverified")


def enroll(device):
    # systemd v262 cryptenroll-password.c reads the key file as bytes and
    # verifies it with CRYPT_ANY_SLOT. The sole slot is the recovery slot.
    # ask-password.c's -n sends only those bytes through the anonymous pipe.
    with subprocess.Popen(("systemd-ask-password", "-n", "--echo=no", "Disk passphrase"),
                          stdout=subprocess.PIPE, env=ENV) as prompt:
        result = subprocess.run(
            ("systemd-cryptenroll", "--unlock-key-file=/dev/stdin", "--tpm2-device=auto",
             "--tpm2-pcrs=7:sha256", "--tpm2-public-key=", "--tpm2-pcrlock=",
             "--tpm2-with-pin=no", device),
            stdin=prompt.stdout, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            env=ENV, check=False,
        )
        require(prompt.wait() == 0 and result.returncode == 0, "enrollment-failed")


def test_token(device, binding):
    started = time.monotonic_ns()
    try:
        run("cryptsetup", "open", "--type", "luks2", "--batch-mode", "--test-passphrase",
            "--token-only", "--token-id", binding["token"], "--key-slot", binding["slot"], device)
    finally:
        elapsed = (time.monotonic_ns() - started) // 1_000_000
        print(f"{TAG}: token-test elapsed_ms={elapsed}", file=sys.stderr)


def live_binding(metadata, identity, name, uid, generation):
    # Only a single TPM token linked exclusively to one of two slots is
    # eligible. The other slot must be the original LUKS2 recovery slot.
    slots, tokens = metadata["keyslots"], metadata["tokens"]
    require(len(slots) == 2 and len(tokens) == 1, "enrollment-ownership-uncertain")
    token_id, token = next(iter(tokens.items()))
    links = token.get("keyslots")
    require(NUMBER.fullmatch(token_id) and isinstance(links, list) and len(links) == 1
            and NUMBER.fullmatch(links[0]) and links[0] in slots
            and token.get("type") == "systemd-tpm2" and token.get("tpm2-pcrs") == [7]
            and token.get("tpm2-pcr-bank") == "sha256" and not token.get("tpm2-pin"),
            "enrollment-ownership-uncertain")
    slot = links[0]
    recovery = (slots.keys() - {slot}).pop()
    require(NUMBER.fullmatch(recovery) and all(info["type"] == "luks2" for info in slots.values()),
            "enrollment-ownership-uncertain")
    unmarked = {key: value for key, value in token.items() if key != TAG}
    return {
        "uuid": identity, "name": name, "uid": uid, "generation": generation,
        "token": token_id, "slot": slot, "recovery": recovery,
        "token_orig": digest(encode(unmarked)), "tpm_keyslot": digest(encode(slots[slot])),
        "recovery_keyslot": digest(encode(slots[recovery])),
    }


def owned_binding(metadata, identity, name, uid, rec):
    tokens = metadata["tokens"]
    require(len(tokens) == 1, "enrollment-ownership-uncertain")
    token_id, token = next(iter(tokens.items()))
    if TAG in token:
        mark = token[TAG]
        generation = mark["generation"]
        require(re.fullmatch(r"[0-9a-f]{32}", generation), "enrollment-ownership-uncertain")
        binding = live_binding(metadata, identity, name, uid, generation)
        require(encode(mark) == encode(binding), "enrollment-ownership-uncertain")
        return binding

    # A cut after cryptenroll and before the mark can leave just the intent.
    # An armed journal alone never authorizes removal of an unmarked key.
    if rec is None or rec["phase"] not in {"enrolling", "disarming"}:
        slot = token.get("keyslots", [])
        if (NUMBER.fullmatch(token_id) and isinstance(slot, list) and len(slot) == 1
                and isinstance(slot[0], str) and NUMBER.fullmatch(slot[0])):
            raise Refusal(f"unmarked-key token={token_id} slot={slot[0]}")
        raise Refusal("enrollment-ownership-uncertain")
    binding = live_binding(metadata, identity, name, uid, rec["generation"])
    require(all(binding.get(key) == value for key, value in rec.items()
                if key not in {"phase", "user", "greeter"}), "enrollment-ownership-uncertain")
    return binding


def check_crypttab(identity, name):
    for filename in ("/etc/crypttab.initramfs", "/etc/crypttab"):
        path = Path(filename)
        if not exists(path):
            continue
        data = read(path)
        # systemd v263 read_line_full (src/basic/fileio.c) also ends records
        # on bare CR and NUL; do not let either hide a record after a comment.
        require(not re.search(rb"\r(?!\n)|\0", data), "foreign-unlock-policy")
        lines = [line.strip(" \t\r") for line in data.decode().split("\n")]
        active = [line for line in lines if line and not line.startswith("#")]
        if not active:
            continue
        # mkinitcpio sd-encrypt does not copy this entry into the initramfs.
        # systemd v263 cryptsetup-generator.c creates the host unit; cryptsetup.c
        # returns on an active mapping before checking keys or the LUKS token.
        require(filename == "/etc/crypttab" and len(active) == 1, "foreign-unlock-policy")
        fields = re.split(r"[ \t]+", active[0])
        root = [name, f"UUID={identity}"]
        require(fields in (root, root + ["none"], root + ["-"]), "foreign-unlock-policy")


def apply(uid):
    with transaction(system=True):
        identity, name, device = root_mapping()
        require(supported(Path("/")), "boot-setup-unsupported")
        check_crypttab(identity, name)
        prior = load()
        require(prior is None or (prior["uid"] == uid and prior["phase"] == "armed"),
                "turn-off-before-rearming")
        base = greeter_base(uid)
        old = header(device)
        # Only a sole recovery slot can supersede a restored armed record.
        recovery = recovery_slot(old)
        rec = {
            "uid": uid, "user": eligible(uid), "uuid": identity, "name": name,
            "generation": uuid.uuid4().hex, "greeter": digest(base), "recovery": recovery,
            "recovery_keyslot": digest(encode(old["keyslots"][recovery])),
        }
        clear_reading()
        save(rec, "enrolling")
        try:
            require(header(device) == old, "luks-header-changed")
            enroll(device)
            metadata = header(device)
            binding = owned_binding(metadata, identity, name, uid, rec)
            token = metadata["tokens"][binding["token"]]
            require(TAG not in token, "enrollment-ownership-uncertain")
            rec.update(binding)
            save(rec, "enrolling")
            test_token(device, binding)
            require(header(device) == metadata, "luks-header-changed")
            replace_token(device, binding["token"], {**token, TAG: binding})
            require(owned_binding(header(device), identity, name, uid, rec) == binding
                    and load() == rec, "enrollment-commit-unverified")
            save(rec, "armed")
            publish("on")
        except (OSError, Refusal, ValueError, KeyError, TypeError, KeyboardInterrupt):
            # A wrong password can leave the original header untouched.
            # Any uncertain write keeps its intent for attended recovery.
            if header(device) == old:
                remove(RECORD)
                publish("off")
            raise


def undo(uid):
    with transaction(system=True):
        identity, name, device = root_mapping()
        rec = load()
        require(rec is None or rec["uid"] == uid, "other-account")
        metadata = header(device)
        if not metadata["tokens"] and len(metadata["keyslots"]) == 1:
            slot = recovery_slot(metadata)
            if rec is not None and rec["phase"] == "disarming":
                require(slot == rec["recovery"] and
                        digest(encode(metadata["keyslots"][slot])) == rec["recovery_keyslot"],
                        "enrollment-revocation-unverified")
            verify_passphrase(device, slot)
            require(header(device) == metadata, "luks-header-changed")
            clear_reading()
            if rec is not None:
                remove(RECORD)
            publish("off")
            return
        binding = owned_binding(metadata, identity, name, uid, rec)
        verify_passphrase(device, binding["recovery"])
        require(header(device) == metadata, "luks-header-changed")
        # A restored root may have a missing or stale record. Record the
        # actual pair before removing it, even on this recovery path.
        clear_reading()
        save(binding, "disarming")
        run("systemd-cryptenroll", f"--wipe-slot={binding['slot']}", device)
        run("sync", device)
        remaining = header(device)
        require(remaining["tokens"] == {} and remaining["keyslots"] == {
            binding["recovery"]: metadata["keyslots"][binding["recovery"]]
        }, "enrollment-revocation-unverified")
        remove(RECORD)
        publish("off")


def read_start_header():
    # The overseer's 0.2 s allowance covers mapping and metadata together.
    started = time.monotonic()
    deadline = started + 0.2
    try:
        identity, name, device = root_mapping(deadline=deadline)
        return identity, name, device, header(device, deadline=deadline)
    finally:
        elapsed = int((time.monotonic() - started) * 1000)
        print(f"{TAG}: header-read elapsed_ms={elapsed}", file=sys.stderr)


def starting_binding(metadata, identity, name, rec):
    if not metadata["tokens"]:
        recovery_slot(metadata)
        publish("off")
        return None
    # The mark names its owner even when a rollback lost the journal.
    require(len(metadata["tokens"]) == 1, "enrollment-ownership-uncertain")
    token = next(iter(metadata["tokens"].values()))
    mark = token.get(TAG)
    require(isinstance(mark, dict) and type(mark.get("uid")) is int and mark["uid"] > 0,
            "enrollment-ownership-uncertain")
    binding = owned_binding(metadata, identity, name, mark["uid"], rec)
    if rec is None or any(rec[key] != value for key, value in binding.items()):
        publish("leftover")
        return None
    publish("on")
    return binding


def greeter_login():
    try:
        # /run lasts one boot. Consume the first start even when Off, when
        # a check fails or when the transaction lock is busy.
        trusted(CONSUMED.parent)
        first = True
        try:
            CONSUMED.mkdir(mode=0o700)
        except FileExistsError:
            first = False
        with transaction():
            clear_reading()
            rec = load()
            identity, name, device, metadata = read_start_header()
            if rec is not None and rec["phase"] != "armed":
                return GREETER_CONFIG
            binding = starting_binding(metadata, identity, name, rec)
            if not first or binding is None:
                return GREETER_CONFIG
            base = greeter_base(rec["uid"])
            user = eligible(rec["uid"])
            require(digest(base) == rec["greeter"] and user == rec["user"], "greeter-changed")
            test_token(device, binding)
            try:
                require(header(device, deadline=time.monotonic() + 0.2) == metadata and load() == rec,
                        "enrollment-ownership-uncertain")
            except (OSError, Refusal, ValueError, KeyError, TypeError, subprocess.TimeoutExpired):
                clear_reading()
                raise
            # Hyprland needs a nonempty command before VGS starts; only the lock plugin's stranded check takes over.
            session = f'\n[initial_session]\nuser = "{user}"\ncommand = "/usr/bin/start-hyprland -- --locked-cmd true"\n'
            put(LOGIN_CONFIG, base + session.encode(), 0o600)
            return LOGIN_CONFIG
    except Refusal as problem:
        print(f"{TAG}: normal login reason={problem}", file=sys.stderr)
    except (OSError, ValueError, KeyError, TypeError, ImportError, subprocess.TimeoutExpired):
        print(f"{TAG}: normal login reason=incomplete-operation", file=sys.stderr)
    return GREETER_CONFIG


def main():
    verb, *args = sys.argv[1:]
    if verb == "status" and len(args) == 2:
        try:
            print(status(args[0], int(args[1])))
        except (Refusal, OSError, ValueError, KeyError, TypeError):
            print("unknown journal-unreadable")
        return
    require(os.geteuid() == 0, "root-required")
    if verb == "greetd" and len(args) == 1:
        config = greeter_login()
        os.execve(args[0], (args[0], "--config", str(config)), ENV)
    require(verb in {"apply", "undo"} and len(args) == 1, "request-invalid")
    uid = int(args[0])
    require(uid > 0 and os.isatty(0), "terminal-required")
    if verb == "apply":
        apply(uid)
    else:
        undo(uid)


def report_refusal(problem):
    messages = {
        "account-locked": "VGS could not confirm that your account can sign in with a password. Ask your administrator to check the account first.",
        "account-unsupported": "VGS cannot use this account for Start without passwords. Ask your administrator to check that it is a local account with a supported login shell.",
        "boot-arguments-unsupported": "VGS does not recognize this disk's startup settings; ask your administrator to check them.",
        "boot-setup-unsupported": "VGS cannot use Start without passwords with this startup setup. Ask your administrator to check the encrypted disk, security chip and VGS login screen.",
        "enrollment-failed": "VGS could not add the disk key. It could not tell why. Check your disk password before trying again.",
        "file-not-regular": "A required settings file is not a regular file; ask your administrator to check it.",
        "foreign-unlock-policy": "VGS found another disk unlock setting; ask your administrator to check it before trying again.",
        "greeter-foreign": "VGS could not verify the sign-in setup; ask your administrator to check it.",
        "greeter-unsupported": "Set up the VGS login screen first.",
        "header-read-timeout": "The disk did not answer in time. Check that the system disk is available, then try again.",
        "luks2-header-unreadable": "VGS could not read the disk's encryption settings. Ask your administrator to check the system disk before trying again.",
        "other-account": "Another user turned this on. Only they can turn it off.",
        "overlay-root": OVERLAY_TEXT,
        "recovery-check-failed": "VGS left the disk key unchanged because it could not verify the disk password. Try again with the password you use at startup.",
        "recovery-slot-unverified": "VGS could not verify the key for your disk password. Ask your administrator to check the disk's encryption settings before trying again.",
        "root-mapping-unsupported": "VGS could not verify the system disk; ask your administrator to check the disk setup.",
        "terminal-required": "Open this again from Settings.",
        "turn-off-before-rearming": "The disk key record belongs to another account or a change is unfinished. Check Start without passwords in Settings. Only the account that set it up can turn it off.",
        "systemd-cryptenroll-failed": "The disk password worked before VGS tried to remove the key. VGS could not confirm removal. Ask your administrator to check the disk keys before restarting.",
        "untrusted-file": "VGS could not trust a required settings file; ask your administrator to check its permissions.",
        "wrong-disk": "The disk is not the one this computer starts from. Ask the person who manages this computer.",
    }
    code = str(problem).partition(" ")[0]
    text = messages.get(code, "VGS could not finish the change. Ask your administrator to check the details below.")
    if code in REPAIR_REASONS:
        text = f"{REPAIR_REASONS[code]} {CHECK_PASSWORD}"
    print(text, file=sys.stderr)
    if text != OVERLAY_TEXT and code not in REPAIR_REASONS:
        # An armed record alone says nothing about a failed write.
        try:
            rec = load()
        except (Refusal, OSError, ValueError, KeyError, TypeError):
            print("VGS could not read the record of the disk key change. "
                  f"Ask your administrator to check the record against the disk. {CHECK_PASSWORD}", file=sys.stderr)
        else:
            if rec is not None and rec["phase"] in {"enrolling", "disarming"}:
                change = "adding" if rec["phase"] == "enrolling" else "removing"
                print(f"VGS found an unfinished attempt at {change} a disk key. "
                      f"Ask your administrator to check whether the key is present. {CHECK_PASSWORD}", file=sys.stderr)
    print(f"{TAG}: refused: {problem}", file=sys.stderr)


if __name__ == "__main__":
    try:
        main()
    except Refusal as problem:
        report_refusal(problem)
        sys.exit(1)
    except (OSError, ValueError, KeyError, TypeError, KeyboardInterrupt):
        report_refusal(Refusal("incomplete-operation"))
        sys.exit(1)
