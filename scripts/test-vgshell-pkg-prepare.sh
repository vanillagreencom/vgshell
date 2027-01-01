#!/usr/bin/env bash
# The packages Auto update builds ahead of a press: bin/lib/pkg-prepare.js
# and the `vgshell pkg` verbs prepared, prepared-close, prepared-leave and
# install-prepared. scripts/fixtures/pkg-review/prepare-test.js holds the
# rows and prepare-tools.js the stand-ins for paru, makepkg, git, pacman,
# bsdtar, sudo and the review agent. No row reaches a real one, the network
# or an elevation. test-vgshell-pkg-run.sh holds Auto update's own order: the
# outcome first, then the builds of the switches that are on.
#
# Each control runs one row on a copy with one rule removed; the row must fail.
set -euo pipefail

source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
for tool in script setsid flock setpriv git; do
  [[ -x /usr/bin/$tool ]] || { echo "test-vgshell-pkg-prepare: status=not-measured missing=$tool"; exit 77; }
done
rows="$repo/scripts/fixtures/pkg-review/prepare-test.js"

# A copy of what the verbs load, so a control can rewrite a file.
make_tree() { # DIR
  mkdir -p "$1/bin" "$1/shell"
  cp -- "$repo/VERSION" "$1/"
  cp -- "$repo/bin/vgshell-pkg" "$repo/bin/vgshell" "$1/bin/"
  cp -R -- "$repo/bin/lib" "$1/bin/lib"
  cp -R -- "$repo/shell/Core" "$1/shell/Core"
  local linked
  for linked in shell/Commons shell/Ui shell/plugins config packaging; do ln -s -- "$repo/$linked" "$1/$linked"; done
}

make_tree "$tmp/tree"
if "$node_bin" "$rows" "$tmp/tree"; then ok "every row"; else fail "a row failed"; fi

# control NAME FILE NEEDLE REPLACEMENT ROW: FILE relative to the tree.
control() {
  local dir="$tmp/control-$1"
  make_tree "$dir"
  python3 -c 'import sys; p, a, b = sys.argv[1:]; s = open(p).read(); assert s.count(a) == 1, s.count(a); open(p, "w").write(s.replace(a, b))' "$dir/$2" "$3" "$4" ||
    { fail "the $1 control's text occurs once in $2"; return; }
  if "$node_bin" "$rows" "$dir" "$5" >"$tmp/control.out" 2>&1; then fail "the $1 mutant passes row $5"; else
    if grep -q "FAIL  $5: AssertionError" "$tmp/control.out"; then ok "the $1 mutant fails row $5"; else fail "the $1 mutant broke row $5: $(head -5 "$tmp/control.out")"; fi
  fi
}
prepare=bin/lib/pkg-prepare.js review=bin/lib/pkg-review.js
control no-sudo-in-build shell/Core/PackageManagers.js '"--no-new-privs", ' '' night
control build-folder-kept shell/Core/PackageManagers.js '"makepkg", "-C", ' '"makepkg", ' night
control recipe-mode $prepare 'process.umask(0o022)' 'process.umask()' night
control command-unread-at-night $prepare 'blocked } = helper(command), bases' 'blocked } = helper(""), bases' command
control command-unread-at-press $prepare 'blocked } = helper(command), run' 'blocked } = helper(""), run' command
control press-setting-unread bin/vgshell-pkg 'autoSettings(false).settings.aurCommand' '""' command
control plugin-folder-files bin/vgshell-pkg 'if (!fs.statSync(dir).isDirectory()) continue;' '' command
control build-of-unmet-package $prepare 'if (brings.length) throw new Error(needs(brings));' '' night
control own-recipe-unreviewed $review 'const own = exempt &&' 'const own =' night
control accepted-recipe-unread $prepare 'if (!judged) review.copyAccepted(path.join(clones, base), clone);' '' night
control flagged-built $prepare 'if (concerns.length) return put(' 'if (false) return put(' night
control review-repeated $prepare 'const judged = known?.concerns &&' 'const judged = false &&' kept
control build-repeated $prepare 'if (judged && known.state === "ready"' 'if (false && known.state === "ready"' kept
control offline-drops-work $prepare 'if (!blocked && !entry.tree &&' 'if (false &&' kept
control blocked-stays-offered $prepare 'if (!blocked && !entry.tree &&' 'if (!entry.tree &&' command
control left-out-returns $prepare 'if (known?.left) return;' '' answers
control automatic-unreviewed $review 'if (settings.enabled === false) return result;' 'if (!settings.enabled) return result;' automatic
control cancelled-review $review 'if (status.kind === "cancelled") throw new Error("The review stopped before it ended.");' '' cancelledReview
control unreviewed-stays $prepare 'known?.concerns && (known.reviewed ||' 'known?.concerns && (true ||' review
control any-setting bin/lib/pkg-config.js 'if (prepares && key !== "Include"' 'if (false && key !== "Include"' settings
control engine-always-owed $prepare 'if (entry.rebuild && require("./engine.js").checkArchQt().state !== "mismatch") return "rebuild";' '' engine
control devel-commit-always $prepare 'entry.names, guard, moved)' 'entry.names, guard, false)' press
control conflict-taken shell/Core/PackageManagers.js '"--nouseask", ' '' press
control order-unread $prepare 'if (brings.length) return needs(brings);' '' stale
control tree-unread $prepare 'review.cloneTree(clone).tree !== press.tree' 'false' guard
control any-folder $prepare 'clone !== path.join(fs.realpathSync(press.clones), press.base)' 'false' guard
control qt-unread $prepare 'if ((installed.get("qt6-base") ?? null) !== entry.qt) return "qt";' '' guard
control installed-unread $prepare 'if (entry.names.some(name => (installed.get(name) ?? null) !== entry.installed[name])) return "installed";' '' guard
control anyway-any-tree $prepare 'row.base === anyway.base && row.tree === anyway.tree' 'row.base === anyway.base' anyway
control shared-lock bin/vgshell-pkg 'if (lock.state !== "held") refuse(lock.state === "busy"' 'if (false) refuse(lock.state === "busy"' terminal
control built-needs-unread-at-night $prepare 'if (brings.push(...missing(' 'if (false && brings.push(...missing(' needs
control built-needs-unread-at-press $prepare 'if (anyway === null) brings.push(' 'if (false) brings.push(' needs
control built-needs-unread-anyway $prepare 'return lacks.length ? 1 : 0;' 'return 0;' needs
control named-packages-refused $prepare 'entry.names, entry.brings);' 'entry.names);' needs
control own-files-any-version $prepare 'own === value || nameOf(own) === value' 'nameOf(own) === nameOf(value)' needs
control one-unreviewed-speaks-for-all $prepare 'shown.some(' 'shown.every(' review
control no-package-limit $prepare 'Math.min(night, performance.now() + HOUR)' 'night' limits
control no-night-limit $prepare 'if (performance.now() >= night) throw' 'if (false) throw' limits

if [[ $failures -gt 0 ]]; then echo "test-vgshell-pkg-prepare: failed=$failures"; exit 1; fi
echo "test-vgshell-pkg-prepare: ok"
