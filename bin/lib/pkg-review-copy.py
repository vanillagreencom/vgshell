#!/usr/bin/env python3
"""Copy a recipe's committed regular files: CLONE EMPTY_PRIVATE_DEST [DELTA].

Print {tree, files, symlinks, compared}; callers list links beside snapshots.
If DELTA is given and AUR_SEEN exists, write the net change to DELTA.
The destination receives no links, Git metadata or untracked build output.
Each copied file must equal the clone's checked-out file at its path, the
file makepkg sources; any other file ends the copy with
`snapshot=failed cause=ValueError error=working-tree-differs path=<path>`.
"""

import json
import os
import re
from pathlib import Path, PurePosixPath
import stat
import subprocess
import sys
import tarfile
import tempfile


def open_checked_out(clone_fd, parts):
    """The clone's regular file at PARTS, opened without following a link."""
    directory = os.dup(clone_fd)
    try:
        for part in parts[:-1]:
            child = os.open(part, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=directory)
            os.close(directory)
            directory = child
        # O_NONBLOCK keeps a planted FIFO from blocking the open.
        fd = os.open(parts[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    finally:
        os.close(directory)
    if not stat.S_ISREG(os.fstat(fd).st_mode):
        os.close(fd)
        raise ValueError("working-tree-not-regular path=" + "/".join(parts))
    return os.fdopen(fd, "rb")


def copy_checked(source, built, output):
    """Copy SOURCE into OUTPUT; True when BUILT holds the same bytes."""
    while chunk := source.read(1 << 16):
        if built.read(len(chunk)) != chunk:
            return False
        output.write(chunk)
    return not built.read(1)


def snapshot(clone, destination, delta=None):
    destination = Path(destination)
    info = destination.lstat()
    if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid()
            or info.st_mode & 0o077 or destination.resolve() != destination
            or any(destination.iterdir())):
        raise ValueError("destination-not-empty-private-directory")

    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null", GIT_ATTR_NOSYSTEM="1",
               GIT_ALLOW_PROTOCOL="", GIT_NO_LAZY_FETCH="1")
    git = ["git", "--no-replace-objects", "-C", clone,
           "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
           "-c", "core.attributesFile=/dev/null"]

    def read(*args):
        return subprocess.run([*git, *args], env=env, check=True,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE).stdout.decode().strip()

    # HEAD is read once; the tree comes from that commit, so the tree key
    # and the archive name the same snapshot. rev-parse prints one line per
    # argument, in argument order.
    commit = read("rev-parse", "--verify", "HEAD^{commit}")
    object_format, objects, tree = read(
        "rev-parse", "--show-object-format", "--path-format=absolute", "--git-path", "objects",
        commit + "^{tree}").split("\n")
    if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", tree):
        raise ValueError("tree-unreadable")
    accepted = None
    if delta is not None:
        # aur-fetch 0.11.3 git_mark_seen updates AUR_SEEN to HEAD. Its view
        # may lack a patch even when that ref points to the reviewed tree.
        # https://docs.rs/crate/aur-fetch/0.11.3/source/src/fetch.rs
        seen = subprocess.run([*git, "show-ref", "--exists", "AUR_SEEN"],
                              env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if seen.returncode == 0:
            accepted = read("rev-parse", "--verify", read("show-ref", "--verify", "--hash", "AUR_SEEN") + "^{commit}^{tree}")
        elif seen.returncode != 2:
            seen.check_returncode()
    files, symlinks = [], []
    # Committed and local attributes may omit or transform archive files.
    # Fresh bare metadata has neither info attributes nor a worktree; this
    # option also prevents archive from reading attributes through its index.
    # Checkout attributes (eol, ident, working-tree-encoding, filters) still
    # changed the clone's files, which makepkg sources (aur-fetch 0.11.3
    # ends its fetch in git reset --hard; paru 2.2.0 install.rs:1127-1176
    # builds that clone), so each archived file must equal its checkout.
    # https://github.com/git/git/blob/v2.56.0/archive.c#L525-L545
    # https://github.com/git/git/blob/v2.56.0/attr.c#L841-L871
    clone_fd = os.open(clone, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        with tempfile.TemporaryDirectory(dir=destination.parent) as metadata, \
                tempfile.TemporaryFile(dir=destination.parent) as stream:
            subprocess.run(["git", "init", "--bare", "--quiet", "--template=",
                            "--object-format=" + object_format, metadata],
                           env=env, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            # Only this read-only archive receives the source object directory.
            # Initialization writes solely into the new private metadata folder.
            bare = ["git", "--no-replace-objects", "--git-dir", metadata,
                    "-c", "core.attributesFile=/dev/null"]
            object_env = {**env, "GIT_OBJECT_DIRECTORY": objects}
            subprocess.run([*bare, "archive", "--worktree-attributes", "--format=tar", commit, "--"],
                           env=object_env, check=True, stdout=stream, stderr=subprocess.PIPE)
            stream.seek(0)
            with tarfile.open(fileobj=stream, mode="r:") as archive:
                for member in archive:
                    name = member.name.rstrip("/")
                    parts = PurePosixPath(name).parts
                    if (not parts or name.startswith("/") or ".." in parts
                            or ".git" in parts or "/".join(parts) != name):
                        raise ValueError("archive-path-unsafe")
                    target = destination.joinpath(*parts)
                    if member.issym():
                        symlinks.append({"path": name, "target": member.linkname})
                    elif member.isdir():
                        # Gitlinks appear as empty directories; no submodule is read.
                        target.mkdir(mode=0o700, parents=True, exist_ok=True)
                    elif member.isreg():
                        target.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                        # extractfile reads archive bytes. extract/extractall also
                        # materialize links and must not receive these recipes.
                        # https://docs.python.org/3/library/tarfile.html#tarfile.TarFile.extractfile
                        with archive.extractfile(member) as source, target.open("xb") as output, \
                                open_checked_out(clone_fd, parts) as built:
                            os.chmod(target, 0o600)
                            if not copy_checked(source, built, output):
                                raise ValueError("working-tree-differs path=" + name)
                        files.append(name)
                    else:
                        raise ValueError("archive-entry-unsupported")
            if accepted is not None:
                # Both operands are tree IDs; no working-tree filters,
                # text conversion, external diff or rename heuristics.
                with Path(delta).open("xb") as patch:
                    os.fchmod(patch.fileno(), 0o600)
                    subprocess.run([*bare, "diff", "--no-ext-diff", "--no-textconv", "--no-color",
                                    "--no-renames", "--unified=3", accepted, tree, "--"],
                                   env=object_env, check=True, stdout=patch, stderr=subprocess.PIPE)
    finally:
        os.close(clone_fd)
    return {"tree": tree, "files": files, "symlinks": symlinks, "compared": accepted is not None}


def main():
    if len(sys.argv) not in (3, 4):
        print("pkg-review-copy: snapshot=arguments", file=sys.stderr)
        return 2
    try:
        print(json.dumps(snapshot(*sys.argv[1:])))
    except (OSError, ValueError, tarfile.TarError, subprocess.CalledProcessError) as error:
        print("pkg-review-copy: snapshot=failed cause=" + type(error).__name__
              + " error=" + " ".join(str(error).split()), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
