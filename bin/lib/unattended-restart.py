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
import shutil
import stat
import subprocess
import sys
import tempfile
import tomllib
import uuid


STEP = "unattended-restart"
TAG = "vgs-unattended-restart"
RECORD_DIR = Path("/var/lib/vgshell/system")
RECORD = RECORD_DIR / "unattended-restart.json"
# Each boot image the loader names, with its backup and the mkinitcpio
# options Arch's linux.preset builds it with: the fallback skips autodetect.
IMAGES = {"default": (RECORD_DIR / "unattended-restart.img", ()),
          "fallback": (RECORD_DIR / "unattended-restart-fallback.img", ("--skiphooks", "autodetect"))}
GATE = Path("/etc/initcpio/vgs-unattended-restart")
HOOK = Path("/etc/initcpio/install/vgs-unattended-restart")
CONFIG = Path("/etc/mkinitcpio.conf.d/99-vgs-unattended-restart.conf")
GREETER_DIR = Path("/etc/systemd/system/greetd.service.d")
# systemd applies drop-ins in file name order (systemd.unit(5)), so this
# one replaces the ExecStart of the greeter step's vgs.conf.
GREETER_DROP = GREETER_DIR / "zz-vgs-unattended-restart.conf"
GREETER_CONFIG = Path("/etc/greetd/vgshell.toml")
BOOT_ID = Path("/proc/sys/kernel/random/boot_id")
PROOF = Path("/run/vgs-unattended-restart")
CONSUMED = Path("/run/vgs-unattended-restart-consumed")
LOGIN_CONFIG = Path("/run/vgs-unattended-restart.toml")
SOURCE = Path(__file__).resolve().parents[2] / "config/system/unattended-restart"
ENV = {"PATH": "/usr/bin", "LC_ALL": "C"}
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
NAME = re.compile(r"[a-zA-Z0-9_-]+")
NUMBER = re.compile(r"[0-9]{1,2}")
HASH = re.compile(r"[0-9a-f]{64}")
MODE = {"next", "always"}


class Refusal(Exception):
    pass


def require(condition, reason):
    if not condition:
        raise Refusal(reason)


def run(*args, data=None, prompt=False):
    result = subprocess.run(
        args, input=data, env=ENV, check=False,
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


def file_hash(path):
    trusted(path)
    require(path.is_file(), "file-not-regular")
    with path.open("rb") as handle:
        return hashlib.file_digest(handle, "sha256").hexdigest()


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


def copy(path, source):
    trusted(source)
    with source.open("rb") as original:
        atomic(path, 0o600, lambda handle: shutil.copyfileobj(original, handle))


def remove(path):
    path.unlink()
    sync_dir(path.parent)


def encode(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode()


def load():
    if not exists(RECORD):
        return None
    rec = json.loads(read(RECORD))
    require(rec["mode"] in MODE and type(rec["uid"]) is int and rec["uid"] > 0
            and UUID.fullmatch(rec["uuid"]) and NUMBER.fullmatch(rec["recovery"])
            and rec["phase"] in {"installing", "enrolling", "armed", "disarming", "spent"}
            and re.fullmatch(r"[0-9a-f]{32}", rec["generation"]), "journal-invalid")
    return rec


def save(rec, phase):
    rec["phase"] = phase
    put(RECORD, encode(rec))


@contextlib.contextmanager
def transaction():
    for path in (RECORD_DIR.parent, RECORD_DIR):
        if not exists(path):
            path.mkdir(mode=0o755)
        trusted(path)
    lock = os.open(RECORD_DIR, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield
    finally:
        os.close(lock)


def status(prefix, uid):
    # Scratch-root callers exercise the admission boundary without probing
    # the running host, even if its own TPM and boot entry match.
    root = Path(prefix or "/")
    if (not (root / "sys/firmware/efi").is_dir()
            or not (root / "sys/class/tpm/tpm0/tpm_version_major").is_file()
            or not (root / "etc/mkinitcpio.conf").is_file()):
        return "absent boot-setup-unsupported - false"
    if prefix:
        return "unknown boot-setup-unverified - false"
    rec = load()
    if rec is not None and rec["uid"] != uid:
        return "denied other-account - true"
    if rec is None:
        try:
            installed()
        except Refusal:
            return "denied install-untrusted - true"
        return "needed off - true"
    # A used grant still leaves the greetd wrapper and the hook; Off removes them.
    reason = {"armed": "armed", "spent": "spent"}.get(rec["phase"], "reconcile")
    return f"ready {reason} {rec['mode']} true"


def cmdline(words):
    uuids = [word.removeprefix("rd.luks.uuid=") for word in words
             if word.startswith("rd.luks.uuid=")]
    names = [word.removeprefix("rd.luks.name=") for word in words
             if word.startswith("rd.luks.name=")]
    other = [word for word in words if word.startswith(("rd.luks", "luks", "cryptdevice=", "cryptkey="))
             and not word.startswith(("rd.luks.uuid=", "rd.luks.name="))]
    require(len(uuids) == 1 and UUID.fullmatch(uuids[0]) and not other and len(names) <= 1,
            "boot-arguments-unsupported")
    name = f"luks-{uuids[0]}"
    if names:
        value, separator, name = names[0].partition("=")
        require(separator and value == uuids[0] and NAME.fullmatch(name), "boot-arguments-unsupported")
    return uuids[0], name


def root_mapping():
    identity, name = cmdline(shlex.split(Path("/proc/cmdline").read_text()))
    source = run("findmnt", "-rn", "--mountpoint", "/", "-o", "SOURCE").decode().strip()
    mapper = Path("/dev/mapper") / name
    mapped = mapper.resolve(strict=True)
    require(Path(source.split("[", 1)[0]).resolve(strict=True) == mapped, "root-mapping-unsupported")
    device = (Path("/dev/disk/by-uuid") / identity).resolve(strict=True)
    slaves = list((Path("/sys/class/block") / mapped.name / "slaves").iterdir())
    require(len(slaves) == 1 and slaves[0].name == device.name
            and stat.S_ISBLK(device.stat().st_mode), "root-mapping-unsupported")
    require(run("cryptsetup", "luksUUID", device).decode().strip() == identity, "wrong-disk")
    return identity, name, device


def journal_disk(rec):
    # Off names the disk from its journal, so a later edit of the boot
    # arguments cannot strand the key it added. A block copy of the disk
    # shares its LUKS UUID and can take the by-uuid link, so the device must
    # also back the open mapping of that UUID: libcryptsetup names it
    # CRYPT-LUKS2-<uuid without dashes>-<name> (lib/libdevmapper.c
    # dm_prepare_uuid; read as dm/uuid in the proof VM, VGS-2860).
    device = (Path("/dev/disk/by-uuid") / rec["uuid"]).resolve(strict=True)
    prefix = f"CRYPT-LUKS2-{rec['uuid'].replace('-', '')}-"
    mappings = [mapping for mapping in Path("/sys/block").glob("dm-*")
                if (mapping / "dm/uuid").read_text().startswith(prefix)]
    require(len(mappings) == 1, "wrong-disk")
    slaves = list((mappings[0] / "slaves").iterdir())
    require(len(slaves) == 1 and slaves[0].name == device.name and stat.S_ISBLK(device.stat().st_mode)
            and run("cryptsetup", "luksUUID", device).decode().strip() == rec["uuid"], "wrong-disk")
    return device


def header(device):
    # The caller only emits a stable refusal, never subprocess output or JSON.
    value = json.loads(run("cryptsetup", "luksDump", "--dump-json-metadata", device))
    require(isinstance(value["keyslots"], dict) and isinstance(value["tokens"], dict),
            "luks2-header-unreadable")
    return value


def recovery_slot(device, metadata):
    slots = metadata["keyslots"]
    require(len(slots) == 1 and not metadata["tokens"], "foreign-unlock-policy")
    slot, info = next(iter(slots.items()))
    require(NUMBER.fullmatch(slot) and info["type"] == "luks2", "recovery-slot-unverified")
    verify_passphrase(device, slot)
    return slot


def verify_passphrase(device, slot):
    # This is also required for Off, independent of the system's sudo policy.
    run("cryptsetup", "open", "--type", "luks2", "--disable-external-tokens", "--tries", "1",
        "--test-passphrase", "--key-slot", slot, device, prompt=True)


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


def greeter_base():
    source = read(GREETER_CONFIG)
    config = tomllib.loads(source.decode())
    require("initial_session" not in config and "default_session" in config
            and config["general"]["service"] == "vgs-greeter", "greeter-unsupported")
    ownership = dict(line.split("=", 1) for line in read(RECORD_DIR / "greeter").decode().splitlines())
    require(digest(source) == ownership.get("config")
            and file_hash(GREETER_DIR / "vgs.conf") == ownership.get("dropin"), "greeter-foreign")
    require(Path("/etc/systemd/system/display-manager.service").resolve()
            == Path("/usr/lib/systemd/system/greetd.service"), "greeter-unsupported")
    return source


def installed_paths(identity, name):
    unit = "vgs-unattended-restart.service"
    crypt = run("systemd-escape", "--template=systemd-cryptsetup@.service", name).decode().strip()
    device = run("systemd-escape", "--path", "--suffix=device", f"/dev/disk/by-uuid/{identity}").decode().strip()
    return {
        HOOK: read(SOURCE / "mkinitcpio"),
        CONFIG: b"HOOKS+=(vgs-unattended-restart)\n",
        GATE / "boot": read(SOURCE / "boot"),
        GATE / "boot.conf": f"{identity} {name}\n".encode(),
        GATE / "restart.service": (
            "[Unit]\nDefaultDependencies=no\n"
            f"After={device} systemd-tpm2-setup-early.service\n"
            f"Requires={device}\nBefore={crypt} sysroot.mount\n"
            "[Service]\nType=oneshot\nRemainAfterExit=yes\n"
            "ExecStart=/usr/bin/bash -p /usr/lib/vgs-unattended-restart\n"
        ).encode(),
        GATE / "before-root.conf": f"[Unit]\nRequires={unit}\nAfter={unit}\n".encode(),
        # systemd-cryptsetup tries the LUKS2 token plugins before it asks
        # unless this variable is off (src/cryptsetup/cryptsetup.c
        # use_token_plugins and
        # https://github.com/systemd/systemd/blob/main/docs/ENVIRONMENT.md), so
        # restart.service stays the only TPM unlock, and a declined or
        # discarded attempt reaches the passphrase prompt.
        GATE / "before-cryptsetup.conf": (
            f"[Unit]\nRequires={unit}\nAfter={unit}\n"
            "[Service]\nEnvironment=SYSTEMD_CRYPTSETUP_USE_TOKEN_MODULE=0\n"
        ).encode(),
        GATE / "cryptsetup-dropin": f"/etc/systemd/system/{crypt}.d/{TAG}.conf\n".encode(),
        GREETER_DROP: (
            "[Service]\nExecStart=\n"
            f"ExecStart=/usr/bin/python3 -I {Path(__file__).resolve()} greetd\n"
        ).encode(),
    }


def clean_files(rec):
    for pathname, expected in rec["files"].items():
        path = Path(pathname)
        require(path in {HOOK, CONFIG, GREETER_DROP} or path.parent == GATE, "journal-invalid")
        if exists(path):
            require(file_hash(path) == expected, "system-file-changed")
            remove(path)
    if exists(GATE):
        # A power cut inside atomic() leaves its private temporary name.
        staged = tuple(f".{Path(pathname).name}." for pathname in rec["files"])
        for path in GATE.iterdir():
            if path.name.startswith(staged) and path.is_file() and not path.is_symlink():
                remove(path)
        GATE.rmdir()
        sync_dir(GATE.parent)


def inspect_image(path):
    return run("lsinitcpio", "-l", path).decode().splitlines()


def loadable(path):
    try:
        return path.stat().st_size > 0 and bool(inspect_image(path))
    except (OSError, Refusal):
        return False


def managed_entry(section, identity, name):
    """The (kernel, image) of a Limine entry in exactly the shape apply rebuilds, else None."""
    options = {}
    for line in section.splitlines():
        key, separator, value = line.strip().partition(":")
        if separator:
            options.setdefault(key.lower(), []).append(value.strip())
    parameters = options.get("cmdline", options.get("kernel_cmdline", []))
    kernel = options.get("path", options.get("kernel_path", []))
    modules = options.get("module_path", [])
    if (options.get("protocol") != ["linux"] or len(parameters) != 1
            or len(kernel) != 1 or len(modules) != 1
            or not re.fullmatch(r"boot\(\):/vmlinuz-[a-zA-Z0-9_.+-]+", kernel[0])
            or not re.fullmatch(r"boot\(\):/[a-zA-Z0-9_.+-]+\.img", modules[0])):
        return None
    try:
        if cmdline(shlex.split(parameters[0])) != (identity, name):
            return None
    except (Refusal, ValueError):
        return None
    return Path("/boot") / kernel[0].split("/")[-1], Path("/boot") / modules[0].split("/")[-1]


def unmanaged(found, path=None):
    # JSON quoting keeps a file name's control characters off the terminal.
    shown = f" path={json.dumps(path.as_posix())}" if path else ""
    return Refusal(f"boot-entry-unmanaged found={found}{shown}")


def carries_kernel(path):
    """Whether an EFI program carries a Linux kernel, as a unified kernel image does."""
    # A UKI holds its kernel in a .linux PE section (UAPI Unified Kernel
    # Image specification); the PE header names each section in a 40-byte
    # record after the optional header (Microsoft PE format, Section Table).
    with path.open("rb") as handle:
        head = handle.read(65536)
    offset = int.from_bytes(head[60:64], "little") if head[:2] == b"MZ" else len(head)
    count = int.from_bytes(head[offset + 6:offset + 8], "little")
    table = offset + 24 + int.from_bytes(head[offset + 20:offset + 22], "little")
    if head[offset:offset + 4] != b"PE\0\0" or table + 40 * count > len(head):
        raise unmanaged("efi-unreadable", path)
    return any(head[start:start + 8].rstrip(b"\0") == b".linux" for start in range(table, table + 40 * count, 40))


def boot_entries(root, menu, identity, name):
    """The kernel and the two images apply rebuilds, from the ESP at root; refuse anything else that can boot."""
    files = [Path(directory, file) for directory, _, names in os.walk(root) for file in names]
    # Limine takes the first limine.conf of several places on this volume,
    # matched case-insensitively (Limine CONFIG.md v12.x, Location of the
    # config file), so with two the one read here may not be the one shown.
    configs = [path for path in files if path.name.lower() == "limine.conf"]
    require(configs, "boot-menu-unsupported")
    if len(configs) > 1:
        raise unmanaged("config", configs[1].relative_to(root))
    text = menu(configs[0]).decode()
    # Limine expands ${NAME} anywhere in the file (CONFIG.md, Macros); this
    # reading does not.
    if "${" in text:
        raise unmanaged("macro")
    # Every entry that names this root must be one of the two images apply
    # rebuilds: any other boots a stock image whose systemd-cryptsetup would
    # use the TPM token without using up the grant.
    matches = []
    for section in re.split(r"(?m)^/+[^\n]+\n", text)[1:]:
        entry = managed_entry(section, identity, name)
        if entry is not None:
            matches.append(entry)
        elif identity in section.lower():
            raise unmanaged("entry")
    main = {(kernel, image) for kernel, image in matches if "fallback" not in image.name}
    require(len(main) == 1, "boot-entry-ambiguous")
    kernel, image = main.pop()
    fallback = {other for candidate, other in matches if candidate == kernel and other != image}
    require(len(fallback) == 1, "passphrase-boot-entry-missing")
    fallback = fallback.pop()
    if not set(matches) <= {(kernel, image), (kernel, fallback)}:
        raise unmanaged("entry")
    # The firmware's own boot entries and other loaders start what the menu
    # does not name, so every initramfs and UKI on the ESP must be one of
    # the two images apply rebuilds.
    for path in files:
        relative = path.relative_to(root)
        lower = relative.as_posix().lower()
        if lower.endswith(".img") and not lower.endswith("-ucode.img"):
            if relative.as_posix() not in {image.name, fallback.name}:
                raise unmanaged("image", relative)
        elif lower.endswith(".efi") and carries_kernel(path):
            raise unmanaged("uki", relative)
    return kernel, image, fallback


def boot_image(identity, name):
    require(Path("/sys/firmware/efi").is_dir()
            and Path("/sys/class/tpm/tpm0/tpm_version_major").read_text().strip() == "2",
            "boot-setup-unsupported")
    loader = run("bootctl", "status", "--no-pager").decode()
    require(re.search(r"^\s*Product:\s+Limine(?:\s|$)", loader, re.MULTILINE),
            "boot-loader-unsupported")
    filesystem = run("findmnt", "-rn", "--mountpoint", "/boot", "-o", "FSTYPE").decode().strip()
    require(filesystem == "vfat", "boot-mount-unsupported")
    for path in (Path("/etc/crypttab.initramfs"), Path("/etc/crypttab")):
        if not exists(path):
            continue
        entries = [line.split() for line in read(path).decode().splitlines()
                   if line.strip() and not line.lstrip().startswith("#")]
        require(not entries, "foreign-unlock-policy")
    # Limine takes a config from an SMBIOS OEM string before any file
    # (Limine CONFIG.md v12.x, Config via SMBIOS).
    for entry in Path("/sys/firmware/dmi/entries").glob("11-*"):
        if b"limine:config:" in (entry / "raw").read_bytes():
            raise unmanaged("smbios-config")
    kernel, image, fallback = boot_entries(Path("/boot"), read, identity, name)
    require(fallback.is_file(), "passphrase-boot-entry-missing")
    kernel_image = Path("/usr/lib/modules") / os.uname().release / "vmlinuz"
    require(file_hash(kernel) == file_hash(kernel_image), "running-kernel-mismatch")
    return kernel, {"default": image, "fallback": fallback}


def install_bridge(rec, paths, kernel, images):
    for path in paths:
        require(not exists(path), "system-file-foreign")
    require(not exists(GATE) and not any(exists(backup) for backup, _ in IMAGES.values()),
            "system-file-foreign")
    for directory in (HOOK.parent, CONFIG.parent):
        if not exists(directory):
            directory.mkdir(mode=0o755)
        trusted(directory)
    GATE.mkdir(mode=0o755)
    sync_dir(GATE.parent)
    # Future normal mkinitcpio builds use this hook for both images, so the
    # fallback entry cannot unlock with the TPM key without using it up.
    # Build both in private staging before replacing the ones the loader uses.
    for path, data in paths.items():
        put(path, data)
    with tempfile.TemporaryDirectory(prefix=".vgs-unattended-", dir=RECORD_DIR) as temp:
        staged = {}
        for kind, (_, options) in IMAGES.items():
            staged[kind] = Path(temp) / f"{kind}.img"
            run("mkinitcpio", "--kernel", kernel, *options, "--generate", staged[kind], "--nopost")
            entries = inspect_image(staged[kind])
            require(any("systemd-cryptsetup-generator" in line for line in entries)
                    and any("usr/lib/vgs-unattended-restart" in line for line in entries),
                    "initramfs-bridge-missing")
        # The journal names both hashes before any backup exists, so cleanup
        # can verify a backup an interruption leaves.
        rec["images"] = {kind: {"path": str(images[kind]), "old": file_hash(images[kind]),
                                "new": file_hash(staged[kind])} for kind in IMAGES}
        save(rec, "installing")
        for kind, image in rec["images"].items():
            path = Path(image["path"])
            copy(IMAGES[kind][0], path)
            require(file_hash(IMAGES[kind][0]) == image["old"], "boot-image-changed")
            copy(path, staged[kind])
            # The file and directory fsyncs did not keep the replaced image on
            # the proof VM's vfat /boot across a later power cut, so sync the
            # whole system as well before anything depends on the new image.
            os.sync()
            require(file_hash(path) == image["new"], "boot-image-publish-failed")
    run("systemctl", "daemon-reload")


def matches_enrollment(rec, metadata):
    slot, token = rec.get("slot"), rec.get("token")
    return (slot in metadata["keyslots"] and token in metadata["tokens"]
            and NUMBER.fullmatch(slot) and NUMBER.fullmatch(token)
            and slot != rec["recovery"]
            and metadata["keyslots"].get(rec["recovery"], {}).get("type") == "luks2"
            and metadata["tokens"][token].get("keyslots") == [slot]
            and digest(encode(metadata["tokens"][token])) in (rec["token_orig"], rec["token_tagged"]))


def adopt_enrollment(rec, metadata):
    # An interruption between systemd-cryptenroll and the journal write
    # leaves one unrecorded slot. Adopt it only in the exact shape this
    # enrollment makes, beside the unchanged passphrase slot.
    added = set(metadata["keyslots"]) - {rec["recovery"]}
    tokens = list(metadata["tokens"].items())
    recovery = metadata["keyslots"].get(rec["recovery"])
    require(rec.get("enrolling") is True and len(added) == 1 and len(tokens) == 1
            and recovery is not None and digest(encode(recovery)) == rec["recovery_keyslot"],
            "enrollment-ownership-uncertain")
    slot = added.pop()
    token_id, token = tokens[0]
    require(NUMBER.fullmatch(slot) and NUMBER.fullmatch(token_id)
            and token.get("type") == "systemd-tpm2" and token.get("keyslots") == [slot]
            and token.get("tpm2-pcrs") == [7] and token.get("tpm2-pcr-bank") == "sha256"
            and TAG not in token, "enrollment-ownership-uncertain")
    rec.update(slot=slot, token=token_id, token_orig=digest(encode(token)),
               token_tagged=digest(encode(token)))
    save(rec, rec["phase"])


def revoke(rec, device):
    metadata = header(device)
    if metadata["tokens"] == {} and set(metadata["keyslots"]) == {rec["recovery"]}:
        return
    if "slot" not in rec:
        adopt_enrollment(rec, metadata)
    slot, token = rec["slot"], rec["token"]
    require(matches_enrollment(rec, metadata), "enrollment-ownership-uncertain")
    run("systemd-cryptenroll", f"--wipe-slot={slot}", device)
    run("sync", device)
    metadata = header(device)
    require(slot not in metadata["keyslots"] and token not in metadata["tokens"],
            "enrollment-revocation-unverified")


def rollback(rec):
    # This is only for an uncommitted setup. Off after a committed setup
    # leaves an inert old hook in any previous image, with no matching token.
    for kind, image in rec.get("images", {}).items():
        path, backup = Path(image["path"]), IMAGES[kind][0]
        # A later mkinitcpio run supersedes the published image, and a kernel
        # removal deletes it with its kernel; a superseded hook is inert once
        # the token is revoked, so either stays as it is and cleanup checks
        # the backup. A power cut can leave vfat's /boot with an empty or
        # truncated image, which the backup replaces.
        if not exists(path):
            continue
        current = file_hash(path)
        if current == image["old"] or (current != image["new"] and loadable(path)):
            continue
        require(exists(backup) and file_hash(backup) == image["old"], "boot-backup-changed")
        copy(path, backup)
        os.sync()
    cleanup(rec)


def cleanup(rec):
    clean_files(rec)
    run("systemctl", "daemon-reload")
    for kind, (backup, _) in IMAGES.items():
        if exists(backup):
            require(file_hash(backup) == rec.get("images", {}).get(kind, {}).get("old"),
                    "boot-backup-changed")
            remove(backup)
    remove(RECORD)


def installed():
    # greetd runs this file as root at every start while the setting is on.
    try:
        trusted(Path(__file__).resolve())
        for name in ("boot", "mkinitcpio"):
            trusted(SOURCE / name)
    except (OSError, Refusal):
        raise Refusal("install-untrusted") from None


def apply(uid, mode):
    require(mode in MODE, "mode-invalid")
    installed()
    username = eligible(uid)
    source = greeter_base()
    with transaction():
        prior = load()
        require(prior is None or prior["uid"] == uid, "other-account")
        require(prior is None, "turn-off-before-rearming")
        identity, name, device = root_mapping()
        old = header(device)
        slot = recovery_slot(device, old)
        kernel, images = boot_image(identity, name)
        paths = installed_paths(identity, name)
        rec = {
            "uid": uid, "user": username, "mode": mode, "uuid": identity,
            "generation": uuid.uuid4().hex, "recovery": slot,
            "recovery_keyslot": digest(encode(old["keyslots"][slot])),
            "greeter": digest(source), "files": {str(path): digest(data) for path, data in paths.items()},
        }
        save(rec, "installing")
        try:
            install_bridge(rec, paths, kernel, images)
            require(header(device) == old, "luks-header-changed")
            rec["enrolling"] = True
            save(rec, "enrolling")
            # The empty options explicitly disable the systemd 262 auto policy lookup.
            run("systemd-cryptenroll", "--tpm2-device=auto", "--tpm2-pcrs=7:sha256",
                "--tpm2-public-key=", "--tpm2-pcrlock=", "--tpm2-with-pin=no", device, prompt=True)
            new = header(device)
            added = set(new["keyslots"]) - {slot}
            require(len(added) == 1 and len(new["tokens"]) == 1
                    and new["keyslots"].get(slot) == old["keyslots"][slot], "enrollment-ownership-uncertain")
            token_id, token = next(iter(new["tokens"].items()))
            new_slot = added.pop()
            require(NUMBER.fullmatch(new_slot) and NUMBER.fullmatch(token_id)
                    and token["type"] == "systemd-tpm2" and token["keyslots"] == [new_slot],
                    "enrollment-ownership-uncertain")
            tagged = dict(token)
            tagged[TAG] = {"generation": rec["generation"], "mode": mode, "recovery": slot}
            rec.update(slot=new_slot, token=token_id, token_orig=digest(encode(token)),
                       token_tagged=digest(encode(tagged)))
            save(rec, "enrolling")
            run("cryptsetup", "open", "--type", "luks2", "--batch-mode", "--test-passphrase",
                "--token-only", "--token-id", token_id, "--key-slot", new_slot, device)
            # The journal reads armed only once the header shows the tag the
            # boot step needs; an interruption before that reads reconcile.
            run("cryptsetup", "token", "import", "--token-replace", "--token-id", token_id,
                "--json-file", "-", device, data=encode(tagged))
            run("sync", device)
            require(header(device)["tokens"].get(token_id) == tagged, "enrollment-commit-unverified")
            save(rec, "armed")
        except (OSError, Refusal, ValueError, KeyError, KeyboardInterrupt):
            save(rec, "enrolling" if "slot" in rec else rec["phase"])
            revoke(rec, device)
            rollback(rec)
            raise


def undo(uid):
    with transaction():
        rec = load()
        if rec is None:
            return
        require(rec["uid"] == uid, "other-account")
        device = journal_disk(rec)
        verify_passphrase(device, rec["recovery"])
        pending = rec["phase"] in {"installing", "enrolling"}
        rec["restore"] = rec.get("restore", pending)
        save(rec, "disarming")
        revoke(rec, device)
        if rec["restore"]:
            rollback(rec)
        else:
            cleanup(rec)


def greeter_login():
    config = GREETER_CONFIG
    try:
        with transaction():
            rec = load()
            if rec is None or rec["phase"] != "armed":
                return config
            line = f"{BOOT_ID.read_text().strip()} {rec['generation']} {rec['mode']}\n"
            proof = read(PROOF).decode() if exists(PROOF) else ""
            # The boot step reads its disk from boot.conf, not the boot
            # arguments, so a used grant is recorded whatever they say; only
            # the sign-in below needs the root they name.
            if rec["mode"] == "next":
                metadata = header(journal_disk(rec))
                if set(metadata["keyslots"]) != {rec["recovery"]} or metadata["tokens"]:
                    return config
                save(rec, "spent")
            identity, _, _ = root_mapping()
            require(identity == rec["uuid"], "wrong-disk")
            if proof != line or exists(CONSUMED):
                return config
            already = os.open(CONSUMED, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
            os.close(already)
            remove(PROOF)
            base = greeter_base()
            user = eligible(rec["uid"])
            require(digest(base) == rec["greeter"] and user == rec["user"], "greeter-changed")
            session = f'\n[initial_session]\nuser = "{user}"\ncommand = "/usr/bin/start-hyprland"\n'
            put(LOGIN_CONFIG, base + session.encode(), 0o600)
            config = LOGIN_CONFIG
    except Refusal as problem:
        print(f"{TAG}: normal login reason={problem}", file=sys.stderr)
    except (OSError, ValueError, KeyError):
        print(f"{TAG}: normal login reason=incomplete-operation", file=sys.stderr)
    return config


def main():
    verb, *args = sys.argv[1:]
    if verb == "status" and len(args) == 2:
        try:
            print(status(args[0], int(args[1])))
        except (Refusal, OSError, ValueError, KeyError):
            print("unknown journal-unreadable - false")
        return
    require(os.geteuid() == 0, "root-required")
    if verb == "greetd" and not args:
        config = greeter_login()
        # Without the greeter step's config greetd starts with its own.
        options = ("--config", str(config)) if exists(config) else ()
        os.execve("/usr/bin/greetd", ("/usr/bin/greetd", *options), ENV)
    require(verb in {"apply", "undo"} and len(args) == (2 if verb == "apply" else 1),
            "request-invalid")
    uid = int(args[0])
    require(uid > 0 and os.isatty(0), "terminal-required")
    if verb == "apply":
        apply(uid, args[1])
    else:
        undo(uid)


if __name__ == "__main__":
    try:
        main()
    except Refusal as problem:
        print(f"{TAG}: refused: {problem}", file=sys.stderr)
        sys.exit(1)
    except (OSError, ValueError, KeyError, KeyboardInterrupt):
        print(f"{TAG}: refused: incomplete-operation", file=sys.stderr)
        sys.exit(1)
