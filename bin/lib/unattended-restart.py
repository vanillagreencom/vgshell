#!/usr/bin/python3 -I
"""Own the disk enrollment and greetd handoff for the closed system step."""

import contextlib
import fcntl
import fnmatch
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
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
RESTART_LOCK = RECORD_DIR / "unattended-restart.lock"
MARK = RECORD_DIR / "unattended-restart.check"
# Each boot image the loader names, with its backup and the mkinitcpio
# options Arch's linux.preset builds it with: the fallback skips autodetect.
IMAGES = {"default": (RECORD_DIR / "unattended-restart.img", ()),
          "fallback": (RECORD_DIR / "unattended-restart-fallback.img", ("--skiphooks", "autodetect"))}
GATE = Path("/etc/initcpio/vgs-unattended-restart")
HOOK = Path("/etc/initcpio/install/vgs-unattended-restart")
CONFIG = Path("/etc/mkinitcpio.conf.d/99-vgs-unattended-restart.conf")
PACMAN_HOOK = Path("/etc/pacman.d/hooks/00-vgs-unattended-restart.hook")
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
LIMINE = Path("/usr/share/limine")
MENU_TOOLS = ("limine-mkinitcpio-hook", "limine-entry-tool", "limine-snapper-sync")
MENU_TOOL_CAUSE = "boot-menu-tool-installed"
# The Boot Loader Interface's vendor GUID (https://systemd.io/BOOT_LOADER_INTERFACE/).
LOADER_PARTITION = Path("/sys/firmware/efi/efivars/LoaderDevicePartUUID-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f")
DMI = Path("/sys/firmware/dmi")
# Where Limine looks for limine.conf on its volume besides its own
# directory (Limine CONFIG.md v12.x, Location of the config file).
CONFIG_HOMES = {"efi/boot", "boot/limine", "boot", "limine", "."}
MANAGED_KEYS = {"protocol", "path", "kernel_path", "module_path", "cmdline", "kernel_cmdline", "comment"}
MANAGED_PATH = r"boot\(\):/((?:[a-zA-Z0-9_][a-zA-Z0-9_.+-]*/)*{})"
KERNEL = re.compile(MANAGED_PATH.format(r"vmlinuz-[a-zA-Z0-9_.+-]+"))
IMAGE = re.compile(MANAGED_PATH.format(r"[a-zA-Z0-9_][a-zA-Z0-9_.+-]*\.img"))
# A refusal of the boot setup a later image build or boot finds stops the
# setting, and status reads it as its reason; any other reads unreadable.
CAUSES = {"boot-entry-unmanaged", "boot-entry-hashed", "boot-menu-editor-enabled", "boot-menu-unsupported",
          "boot-entry-ambiguous", "passphrase-boot-entry-missing", "boot-file-unmanaged",
          "boot-file-unreadable", "boot-loader-differs", "boot-volume-mismatch", "boot-mount-unsupported",
          "boot-mount-nested", "boot-mount-subdirectory", "boot-mount-unreadable",
          MENU_TOOL_CAUSE, "boot-setup-unreadable"}
MENU_TEXT = "Unattended restart needs a boot menu that VGS can check. VGS does not change the boot menu."
MACRO_TEXT = "The boot menu uses Limine macros, which VGS cannot check."
EDITOR_TEXT = ("Set editor_enabled: no in limine.conf. "
               "While the boot menu editor is on, anyone at the menu can change an entry.")
ENTRY_TEXT = "The boot menu has an entry that VGS does not manage."
SNAPSHOT_TEXT = ("The boot menu has snapshot boot entries (limine-snapper-sync). "
                 "If you turn them off, you cannot start an older snapshot from the menu.")
HASHED_TEXT = ("The boot menu uses Limine path checksums (ENABLE_VERIFICATION in /etc/limine-entry-tool.conf). "
               "If you turn them off, Limine does not find a damaged boot file at start.")
PAIR_TEXT = "The boot menu needs one main entry and one fallback entry for the kernel."
FILE_TEXT = ("Unattended restart needs a boot partition that holds only Limine, its menu, "
             "the kernel, its two boot images and microcode.")
LOADER_TEXT = "The boot loader on the boot partition differs from the installed Limine."


class Refusal(Exception):
    def __init__(self, reason, text=""):
        super().__init__(reason)
        self.text = text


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
            and UUID.fullmatch(rec["uuid"]) and NAME.fullmatch(rec["name"])
            and NUMBER.fullmatch(rec["recovery"])
            and rec["phase"] in {"installing", "enrolling", "armed", "disarming", "spent", "disarmed"}
            and rec.get("cause", "boot-setup-unreadable") in CAUSES
            and (rec["phase"] != "disarmed" or "cause" in rec)
            and re.fullmatch(r"[0-9a-f]{32}", rec["generation"]), "journal-invalid")
    return rec


def save(rec, phase):
    rec["phase"] = phase
    put(RECORD, encode(rec))


def mark():
    # An empty file is enough. Its creation must precede the hook's lock
    # attempt, including when another hook has already left the request.
    fd = os.open(MARK, os.O_CREAT | os.O_WRONLY | os.O_NOFOLLOW, 0o600)
    os.close(fd)
    sync_dir(RECORD_DIR)


def marked():
    try:
        MARK.lstat()
    except FileNotFoundError:
        return False
    return True


def acquire(lock, wait):
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
    except BlockingIOError:
        if wait:
            raise
        return False
    return True


class Handoff:
    activation = None
    sign_in = False
    stopped = False


@contextlib.contextmanager
def transaction(*, system=False, wait=True):
    """Apply and Off take the system lock first. Only restart holders drain marks."""
    for path in (RECORD_DIR.parent, RECORD_DIR):
        if system and not exists(path):
            path.mkdir(mode=0o755)
        trusted(path)
    with contextlib.ExitStack() as held:
        if system:
            directory = os.open(RECORD_DIR, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
            held.callback(os.close, directory)
            require(acquire(directory, True), "system-lock-busy")
        else:
            mark()
        # Keep the inode across Off and re-enrollment, including while a
        # hook that opened it before Off is still trying to take the lock.
        lock = os.open(RESTART_LOCK, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        held.callback(os.close, lock)
        trusted(RESTART_LOCK)
        if not acquire(lock, wait):
            yield None
            return
        handoff = Handoff()
        try:
            yield handoff
        finally:
            finish(lock, handoff, wait)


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
    # Status is an unprivileged snapshot of the atomic journal. Taking the
    # lock here could strand a hook's request with a reader unable to act.
    rec = load()
    if rec is not None and rec["uid"] != uid:
        return "denied other-account - true"
    if rec is None:
        try:
            installed()
        except Refusal:
            return "denied install-untrusted - true"
        return "needed off - true"
    # A used or stopped grant still leaves the greetd wrapper and the hook;
    # Off removes them.
    reason = {"armed": "armed", "spent": "spent", "disarmed": rec.get("cause")}.get(rec["phase"], "reconcile")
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
        PACMAN_HOOK: read(SOURCE / "pacman.hook").replace(
            b"@TARGETS@", "\n".join(f"Target = {package}" for package in MENU_TOOLS).encode()),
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
        GATE / "judge": f"{Path(__file__).resolve()}\n".encode(),
        GREETER_DROP: (
            "[Service]\nExecStart=\n"
            f"ExecStart=/usr/bin/python3 -I {Path(__file__).resolve()} greetd\n"
        ).encode(),
    }


def clean_files(rec):
    for pathname, expected in rec["files"].items():
        path = Path(pathname)
        require(path in {HOOK, CONFIG, PACMAN_HOOK, GREETER_DROP} or path.parent == GATE, "journal-invalid")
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


def menu_sections(text):
    """The global options, then each entry as (its title path, its options)."""
    options = []
    sections = [((), options)]
    titles = []
    for line in text.splitlines():
        line = line.strip()
        # Limine comments sit on their own lines (CONFIG.md v12.x, Structure).
        if not line or line.startswith("#"):
            continue
        entry = re.fullmatch(r"(/+)\+?(.*)", line)
        if entry:
            titles = [*titles[:len(entry[1]) - 1], entry[2].strip()]
            options = []
            sections.append((tuple(titles), options))
            continue
        key, separator, value = line.partition(":")
        if separator:
            # Option names are not case sensitive (CONFIG.md, Options).
            options.append((key.strip().lower(), value.strip()))
    return sections[0][1], sections[1:]


def managed_entry(options, identity, name):
    """The (kernel, image, hashed) of an entry in exactly the shape apply rebuilds, else None."""
    def values(*keys):
        return [value for key, value in options if key in keys]
    kernel, modules = values("path", "kernel_path"), values("module_path")
    parameters = values("cmdline", "kernel_cmdline")
    if ({key for key, _ in options} - MANAGED_KEYS or values("protocol") != ["linux"]
            or len(parameters) != 1 or len(kernel) != 1 or len(modules) != 1):
        return None
    # A Limine path may end in #<blake2b hash> (CONFIG.md, Paths).
    files = [KERNEL.fullmatch(kernel[0].split("#", 1)[0]), IMAGE.fullmatch(modules[0].split("#", 1)[0])]
    if not all(files):
        return None
    try:
        if cmdline(shlex.split(parameters[0])) != (identity, name):
            return None
    except (Refusal, ValueError):
        return None
    return files[0][1], files[1][1], "#" in kernel[0] + modules[0]


def shown(value):
    # JSON quoting keeps a file or entry name's control characters off the terminal.
    return json.dumps(str(value))


def boot_menu(text, identity, name):
    """The managed kernel, image and fallback image, relative to the boot partition; refuse any other entry."""
    options, sections = menu_sections(text)
    entries, unmanaged, snapshots, others = [], [], False, False
    for titles, local in sections:
        # A directory entry holds only comments; its sub-entries follow it.
        if all(key == "comment" for key, _ in local):
            continue
        # The refusal explains snapshot entries apart from other entries, so
        # one under a Snapshots directory is never managed.
        snapshot = any(title.lower() == "snapshots" for title in titles)
        shape = None if snapshot else managed_entry(local, identity, name)
        if shape is None:
            unmanaged.append(titles[-1])
            snapshots, others = snapshots or snapshot, others or not snapshot
        else:
            entries.append((titles[-1], *shape))
    managed = set()
    mains = {(kernel, image) for _, kernel, image, _ in entries if "fallback" not in PurePosixPath(image).name}
    if len(mains) == 1:
        kernel, image = next(iter(mains))
        fallbacks = {other for _, candidate, other, _ in entries if candidate == kernel and other != image}
        if len(fallbacks) == 1:
            managed = {kernel, image, *fallbacks}
            extra = [title for title, kernel_path, image_path, _ in entries
                     if not {kernel_path, image_path} <= managed]
            unmanaged += extra
            others = others or bool(extra)
    problems = []
    # Limine expands ${NAME} anywhere in the file (CONFIG.md, Macros); this
    # reading does not.
    if "${" in text:
        problems.append(("boot-entry-unmanaged found=macro", MACRO_TEXT))
    # The editor changes an entry at the boot menu, past this check.
    editor = [value for key, value in options if key == "editor_enabled"]
    if set(editor) != {"no"}:
        problems.append(("boot-menu-editor-enabled", EDITOR_TEXT))
    if unmanaged:
        problems.append((f"boot-entry-unmanaged entry={shown(unmanaged[0])}",
                         "\n".join([ENTRY_TEXT] * others + [SNAPSHOT_TEXT] * snapshots)))
    if any(hashed for *_, hashed in entries):
        problems.append(("boot-entry-hashed", HASHED_TEXT))
    if len(mains) != 1:
        problems.append(("boot-entry-ambiguous", PAIR_TEXT))
    elif not managed:
        problems.append(("passphrase-boot-entry-missing", PAIR_TEXT))
    if problems:
        raise Refusal(problems[0][0], "\n".join([MENU_TEXT, *dict.fromkeys(text for _, text in problems)]))
    return kernel, image, (managed - {kernel, image}).pop()


def boot_entries(root, reader, identity, name, loaders):
    """The kernel and the two images apply rebuilds, from the boot partition at root; refuse any other file."""
    def unreadable(error):
        raise Refusal(f"boot-file-unreadable path={shown(Path(error.filename).relative_to(root).as_posix())}")
    files = sorted(Path(directory, file).relative_to(root).as_posix()
                   for directory, _, names in os.walk(root, onerror=unreadable) for file in names)
    # Limine reads the first limine.conf of several places, matched case
    # insensitively (CONFIG.md, Location of the config file), so with two
    # the one read here may not be the one shown.
    configs = [file for file in files if PurePosixPath(file).name.lower() == "limine.conf"]
    require(len(configs) == 1, f"boot-menu-unsupported count={len(configs)}")
    # limine-mkinitcpio-hook rewrites limine.conf at each mkinitcpio run, so
    # the next Enable, image build or boot judges a regenerated menu afresh;
    # its snapshot entries and found loaders refuse as unmanaged entries.
    kernel, image, fallback = boot_menu(reader(root / configs[0]).decode(), identity, name)
    references = {digest(reader(path)) for path in loaders.glob("BOOT*.EFI")}
    homes = set(CONFIG_HOMES)
    for file in files:
        # A microcode image is allowed by name alone, since no entry may
        # name an image other than the two managed ones. systemd's
        # systemd-boot-random-seed.service rewrites loader/random-seed at
        # every boot because Limine sets LoaderFeatures, and Limine does not
        # read it: bootctl status lists "Support for passing random seed to
        # OS" as absent for Limine 12.11.3 (proof VM, VGS-2860).
        if (file in {configs[0], kernel, image, fallback, "loader/random-seed"}
                or file.lower().endswith("-ucode.img")):
            continue
        path = PurePosixPath(file)
        if not fnmatch.fnmatchcase(path.name.upper(), "BOOT*.EFI"):
            raise Refusal(f"boot-file-unmanaged path={shown(file)}", FILE_TEXT)
        if digest((root / file).read_bytes()) not in references:
            raise Refusal(f"boot-loader-differs path={shown(file)}", LOADER_TEXT)
        # Limine looks first beside the program that started it.
        homes.add(path.parent.as_posix().lower())
    require(PurePosixPath(configs[0]).parent.as_posix().lower() in homes,
            f"boot-menu-unsupported path={shown(configs[0])}")
    return root / kernel, root / image, root / fallback


def boot_mount(data):
    # findmnt(8) --kernel reads the mount namespace; --list keeps all rows
    # flat, including mounts a subtree walk of /boot could miss.
    try:
        rows = json.loads(data)["filesystems"]
        targets = [row["target"] for row in rows]
        if not targets or not all(target.startswith("/") for target in targets):
            raise ValueError
        mounts = [row for row in rows if row["target"] == "/boot"]
        if len(mounts) == 1:
            root, filesystem, partition = (mounts[0][key] for key in ("fsroot", "fstype", "partuuid"))
            if not isinstance(root, str) or not root.startswith("/") or not isinstance(filesystem, str):
                raise ValueError
            if partition is not None and not isinstance(partition, str):
                raise ValueError
    except (AttributeError, KeyError, TypeError, ValueError):
        raise Refusal("boot-mount-unreadable") from None
    for target in targets:
        require(not target.startswith("/boot/"), f"boot-mount-nested path={shown(target)}")
    require(len(mounts) == 1 and filesystem == "vfat", "boot-mount-unsupported")
    require(root == "/", f"boot-mount-subdirectory root={shown(root)}")
    return (partition or "").lower()


def boot_volume():
    try:
        mounts = run("findmnt", "--kernel", "--list", "--json", "-o", "TARGET,FSROOT,FSTYPE,PARTUUID")
    except (OSError, Refusal):
        raise Refusal("boot-mount-unreadable") from None
    partition = boot_mount(mounts)
    # Limine sets the Boot Loader Interface variable LoaderDevicePartUUID to
    # the partition it started from, as NUL-terminated UTF-16 after
    # efivarfs's 4 attribute bytes (https://systemd.io/BOOT_LOADER_INTERFACE/;
    # kernel Documentation/filesystems/efivarfs.rst). A missing one reads as
    # a mismatch, since the menu read here may not be the one shown.
    try:
        started = LOADER_PARTITION.read_bytes()[4:].decode("utf-16-le").rstrip("\0").lower()
    except (OSError, UnicodeDecodeError):
        started = ""
    require(UUID.fullmatch(started) and started == partition, "boot-volume-mismatch")


def menu_tool(packages):
    return next((package for package in MENU_TOOLS if package in packages), None)


def boot_layout(identity, name):
    """The boot partition's kernel and two images, judged at Enable, at each image build and at each boot."""
    package = menu_tool(set(run("pacman", "-Qq").decode().splitlines()))
    if package is not None:
        raise Refusal(f"{MENU_TOOL_CAUSE} package={package}",
                      f"Unattended restart cannot follow boot menu changes made by {package}.")
    boot_volume()
    # Limine takes a config from an SMBIOS OEM string before any file
    # (CONFIG.md, Config via SMBIOS). The entries directory is the
    # dmi-sysfs driver's, so without it the table goes unread.
    entries = DMI / "entries"
    if exists(DMI / "tables/DMI") and not entries.is_dir():
        raise Refusal("boot-entry-unmanaged found=smbios-unreadable")
    for entry in entries.glob("11-*"):
        if b"limine:config:" in (entry / "raw").read_bytes():
            raise Refusal("boot-entry-unmanaged found=smbios-config")
    return boot_entries(Path("/boot"), read, identity, name, LIMINE)


def boot_image(identity, name):
    require(Path("/sys/firmware/efi").is_dir()
            and Path("/sys/class/tpm/tpm0/tpm_version_major").read_text().strip() == "2",
            "boot-setup-unsupported")
    loader = run("bootctl", "status", "--no-pager").decode()
    require(re.search(r"^\s*Product:\s+Limine(?:\s|$)", loader, re.MULTILINE),
            "boot-loader-unsupported")
    for path in (Path("/etc/crypttab.initramfs"), Path("/etc/crypttab")):
        if not exists(path):
            continue
        entries = [line.split() for line in read(path).decode().splitlines()
                   if line.strip() and not line.lstrip().startswith("#")]
        require(not entries, "foreign-unlock-policy")
    kernel, image, fallback = boot_layout(identity, name)
    require(fallback.is_file(), "passphrase-boot-entry-missing")
    kernel_image = Path("/usr/lib/modules") / os.uname().release / "vmlinuz"
    require(file_hash(kernel) == file_hash(kernel_image), "running-kernel-mismatch")
    return kernel, {"default": image, "fallback": fallback}


def install_bridge(rec, paths, kernel, images):
    for path in paths:
        require(not exists(path), "system-file-foreign")
    require(not exists(GATE) and not any(exists(backup) for backup, _ in IMAGES.values()),
            "system-file-foreign")
    for directory in (HOOK.parent, CONFIG.parent, PACMAN_HOOK.parent):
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
            and digest(encode(metadata["tokens"][token])) in
            (rec["token_orig"], rec.get("token_pending"), rec["token_tagged"]))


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
        for name in ("boot", "mkinitcpio", "pacman.hook"):
            trusted(SOURCE / name)
    except (OSError, Refusal):
        raise Refusal("install-untrusted") from None


def replace_token(device, token_id, token):
    run("cryptsetup", "token", "import", "--token-replace", "--token-id", token_id,
        "--json-file", "-", device, data=encode(token))
    run("sync", device)
    require(header(device)["tokens"].get(token_id) == token, "enrollment-commit-unverified")


def abandon(rec, device):
    save(rec, "enrolling" if "slot" in rec else rec["phase"])
    revoke(rec, device)
    rollback(rec)


def apply(uid, mode):
    require(mode in MODE, "mode-invalid")
    installed()
    username = eligible(uid)
    with transaction(system=True) as handoff:
        source = greeter_base()
        prior = load()
        require(prior is None or prior["uid"] == uid, "other-account")
        require(prior is None, "turn-off-before-rearming")
        identity, name, device = root_mapping()
        old = header(device)
        slot = recovery_slot(device, old)
        kernel, images = boot_image(identity, name)
        paths = installed_paths(identity, name)
        rec = {
            "uid": uid, "user": username, "mode": mode, "uuid": identity, "name": name,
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
            grant = {"generation": rec["generation"], "mode": mode, "recovery": slot}
            pending = {**token, TAG: {**grant, "mode": "pending"}}
            tagged = {**token, TAG: grant}
            rec.update(slot=new_slot, token=token_id, token_orig=digest(encode(token)),
                       token_pending=digest(encode(pending)), token_tagged=digest(encode(tagged)))
            save(rec, "enrolling")
            run("cryptsetup", "open", "--type", "luks2", "--batch-mode", "--test-passphrase",
                "--token-only", "--token-id", token_id, "--key-slot", new_slot, device)
            # A package can finish while the enrollment prompt is open.
            # The boot script refuses pending, even after a power cut.
            boot_layout(identity, name)
            replace_token(device, token_id, pending)
            save(rec, "enrolling")
            handoff.activation = (rec, device, tagged)
        except (OSError, Refusal, ValueError, KeyError, KeyboardInterrupt):
            abandon(rec, device)
            raise
    if handoff.stopped:
        raise Refusal("boot-setup-unreadable")


def undo(uid):
    with transaction(system=True):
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


def rejudge(rec):
    """The cause that stops an armed setting, or None while the boot setup still passes Enable's check."""
    try:
        boot_layout(rec["uuid"], rec["name"])
    except Refusal as problem:
        cause = str(problem).split()[0]
        return cause if cause in CAUSES else "boot-setup-unreadable"
    except (OSError, ValueError):
        return "boot-setup-unreadable"
    return None


def disarm(rec, cause):
    # The journal names the cause before the header changes, so an
    # interruption reads reconcile and Off finishes from it. No passphrase
    # can be asked here, and revoke wipes only the verified VGS slot.
    rec["cause"] = cause
    save(rec, "disarming")
    revoke(rec, journal_disk(rec))
    save(rec, "disarmed")
    print(f"{TAG}: stopped reason={cause}", file=sys.stderr)


def settle(handoff, exhausted):
    rec = load()
    if rec is None:
        return
    phase = rec["phase"]
    if handoff.activation is not None and phase in {"enrolling", "armed"} and not exhausted:
        applying, device, tagged = handoff.activation
        # The directory lock keeps other Apply and Off calls out while
        # a hook can still stop this generation between restart holds.
        require(rec["generation"] == applying["generation"], "journal-invalid")
        try:
            if phase == "enrolling":
                current = header(device)["tokens"].get(rec["token"])
                require(digest(encode(current)) == rec["token_pending"], "enrollment-ownership-uncertain")
            boot_layout(rec["uuid"], rec["name"])
            if phase == "enrolling":
                # The real mode is the last disk change. Only acknowledge
                # it after readback so status cannot report a pending token
                # as armed. Until then the next holder can roll it back.
                replace_token(device, rec["token"], tagged)
                save(rec, "armed")
        except (OSError, Refusal, ValueError, KeyError, KeyboardInterrupt):
            handoff.activation = None
            abandon(rec, device)
            raise
    elif phase == "enrolling" and "token_pending" in rec:
        # An interrupted activation can have either exact digest, including
        # the real mode if the process died before the journal acknowledgement.
        abandon(rec, journal_disk(rec))
    elif phase == "disarming":
        # Off may have failed after recording its intent. A pending hook
        # still needs the verified slot gone before we can clear its mark.
        if "cause" in rec:
            disarm(rec, rec["cause"])
        else:
            revoke(rec, journal_disk(rec))
        handoff.stopped = True
    elif phase == "armed" or (phase == "spent" and handoff.sign_in):
        cause = "boot-setup-unreadable" if exhausted else rejudge(rec)
        if cause is not None:
            disarm(rec, cause)
            handoff.stopped = True


def finish(lock, handoff, wait):
    failure = None
    for attempt in range(4):
        if attempt and not acquire(lock, wait):
            break
        try:
            # A hook that lost the lock before this clear has already
            # published its change. On the third repeat leave the mark
            # in place and stop the grant even if the last read was clean.
            exhausted = attempt == 3
            if not exhausted:
                MARK.unlink(missing_ok=True)
            settle(handoff, exhausted)
        except (OSError, Refusal, ValueError, KeyError, KeyboardInterrupt) as problem:
            failure = problem
            mark()
        finally:
            fcntl.flock(lock, fcntl.LOCK_UN)
        # A hook arriving after this look can take the free lock itself.
        if not marked():
            break
    if failure is not None:
        raise failure


def judge_armed(check):
    # Image builds and package transactions never wait on Apply or Off.
    with transaction(wait=False) as held:
        if held is None:
            return
        rec = load()
        if rec is None or rec["phase"] != "armed":
            return
        cause = check(rec)
        if cause is not None:
            disarm(rec, cause)


def package_change(_rec):
    # alpm-hooks(5): NeedsTargets provides the matched package names on stdin.
    if menu_tool(set(sys.stdin.read().splitlines())) is not None:
        return MENU_TOOL_CAUSE
    return None


def greeter_login():
    config = GREETER_CONFIG
    try:
        with transaction() as handoff:
            rec = load()
            if rec is None or rec["phase"] != "armed":
                return config
            line = f"{BOOT_ID.read_text().strip()} {rec['generation']} {rec['mode']}\n"
            proof = read(PROOF).decode() if exists(PROOF) else ""
            # The boot step reads its disk from boot.conf, not the boot
            # arguments, so a used grant is recorded whatever they say; only
            # the sign-in below needs the root they name.
            sign_in = rec["mode"] == "always"
            if rec["mode"] == "next":
                metadata = header(journal_disk(rec))
                sign_in = set(metadata["keyslots"]) == {rec["recovery"]} and not metadata["tokens"]
                if sign_in:
                    save(rec, "spent")
            # A boot-time refusal stops sign-in even if the earlier disk
            # unlock already succeeded.
            cause = rejudge(rec)
            if cause is not None:
                disarm(rec, cause)
                return config
            if not sign_in:
                return config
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
            handoff.sign_in = True
        return GREETER_CONFIG if handoff.stopped else config
    except Refusal as problem:
        print(f"{TAG}: normal login reason={problem}", file=sys.stderr)
    except (OSError, ValueError, KeyError):
        print(f"{TAG}: normal login reason=incomplete-operation", file=sys.stderr)
    return GREETER_CONFIG


def main():
    verb, *args = sys.argv[1:]
    if verb == "status" and len(args) == 2:
        try:
            print(status(args[0], int(args[1])))
        except (Refusal, OSError, ValueError, KeyError):
            print("unknown journal-unreadable - false")
        return
    require(os.geteuid() == 0, "root-required")
    if verb in {"judge", "judge-packages"} and not args:
        judge_armed(rejudge if verb == "judge" else package_change)
        return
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
        if problem.text:
            print(problem.text, file=sys.stderr)
        sys.exit(1)
    except (OSError, ValueError, KeyError, KeyboardInterrupt):
        print(f"{TAG}: refused: incomplete-operation", file=sys.stderr)
        sys.exit(1)
