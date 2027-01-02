#!/usr/bin/env bash
# The vgs.devtools engine, shell/plugins/vgs.devtools/bin/devtools, and its
# floating TUI scripts, tui/devtools.sh and the entry scripts that run it.
# Every command a row reaches is a
# stub on a PATH that holds nothing else but the tools the engine and
# `vgshell pkg run` need: mise keeps its installs in a scratch state and data
# directory and records each call that changes something, with the
# MISE_MINIMUM_RELEASE_AGE it ran under; pacman records its argv; sudo runs
# the rest of its argv; uname answers the machine a row names; gum's
# filter records the lines it was offered and answers the one $GUM_PICK
# names, or exits $GUM_STATUS. No row
# reaches a real package manager, the owner's mise config or a live session.
#
# Rows run under `unshare -rm` with a fixture os-release bound over
# /etc/os-release, so pacman is the primary whatever the host; without user
# namespaces the suite exits 77. A verb that changes the system runs on a
# pseudo-terminal script(1) opens, as the floating TUI's is.
#
# Update all previews and runs only eligible installed rows that mise reports
# as outdated. A failed lookup stops both paths before any mutation.
# Controls run a row against a copy of the plugin with one rule removed
# from the engine or CatalogLogic.js, and that row must fail.
# loads: shell/plugins/vgs.devtools/* -- the cases run the plugin scripts they name
set -euo pipefail

source "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/vgshell-rows.sh"
for tool in script setsid timeout unshare; do
  command -v "$tool" >/dev/null || { echo "test-devtools: status=not-measured missing=$tool"; exit 77; }
done
unshare -rm true 2>/dev/null || { echo "test-devtools: status=not-measured missing=user-namespaces"; exit 77; }
script_bin="$(command -v script)"

tools="$tmp/tools"; mkdir -p "$tools"
for tool in bash sh readlink dirname sleep cat env mkdir rm mktemp mv; do
  found="$(command -v "$tool")" || { echo "test-devtools: status=not-measured missing=$tool"; exit 77; }
  ln -s -- "$found" "$tools/$tool"
done
ln -s -- "$node_bin" "$tools/node"

stubs="$tmp/stubs"; mkdir -p "$stubs"
# pacman writes one line per call to $LOG: its name, then each argument in
# brackets.
printf '#!/bin/sh\nprintf "pacman" >>"$LOG"; for a; do printf " [%%s]" "$a" >>"$LOG"; done; echo >>"$LOG"\n' >"$stubs/pacman"
printf '#!/bin/sh\ncase "$1" in -k) exit 0 ;; -n) shift ;; esac\nexec "$@"\n' >"$stubs/sudo"
printf '#!/bin/sh\necho "$STUB_MACHINE"\n' >"$stubs/uname"
cat >"$stubs/gum" <<'SH'
#!/bin/sh
case "$1" in
  choose)
    if [ -z "${GUM_CHOICE+x}" ]; then echo "Install without review"; exit 0; fi
    printf '%s\n' "$@" >>"$GUM_OFFERED.choice"
    printf '%s\n' "$GUM_CHOICE"
    exit "${GUM_CHOICE_STATUS:-0}" ;;
  style) exit 0 ;;
  filter)
    cat >"$GUM_OFFERED"
    [ -z "${GUM_STATUS-}" ] || exit "$GUM_STATUS"
    printf '%s\n' "$GUM_PICK" ;;
  *) exit 64 ;;
esac
SH
# mise: $MISE_STATE/installed holds one installed key per line,
# $MISE_STATE/global-extra the global config's keys no install backs,
# $MISE_STATE/auto_prune the setting, and $MISE_STATE/which/<command> what
# `mise which` answers. A call that changes something is
# logged as `mise [arg]... {age=<MISE_MINIMUM_RELEASE_AGE>}`.
cat >"$stubs/mise" <<'EOF'
#!/bin/bash
set -u
st="$MISE_STATE"
log() { printf 'mise' >>"$LOG"; for a; do printf ' [%s]' "$a" >>"$LOG"; done; printf ' {age=%s}\n' "${MISE_MINIMUM_RELEASE_AGE-unset}" >>"$LOG"; }
key() { local k="${1/\[*\]/}"; printf '%s' "${k%%@*}"; }
dir() { printf '%s/installs/%s' "$MISE_DATA_DIR" "$(key "$1" | tr ':/' '--')"; }
entries() { # FILE...
  local first=1 k
  printf '{'
  for f in "$@"; do
    [ -f "$f" ] || continue
    while IFS= read -r k; do
      [ -n "$k" ] || continue
      [ $first = 1 ] || printf ','
      first=0
      active="$(cat "$st/version/${k//\//--}" 2>/dev/null || echo 1.0.0)"
      versions="$(cat "$st/versions/${k//\//--}" 2>/dev/null || echo "$active")"
      req="$(cat "$st/requested/${k//\//--}" 2>/dev/null || true)"
      printf '"%s":[' "$k"
      vf=1
      for v in $versions; do
        [ $vf = 1 ] || printf ','
        vf=0
        printf '{"version":"%s","installed":%s,"active":%s%s,"source":{"type":"mise.toml","path":"g"}}' "$v" "$([ "$f" = "$st/installed" ] && echo true || echo false)" "$([ "$v" = "$active" ] && echo true || echo false)" "$([ -n "$req" ] && printf ',"requested_version":"%s"' "$req")"
      done
      printf ']'
    done <"$f"
  done
  printf '}\n'
}
case "$1" in
  --version) echo "2026.9.9 linux-x64 (stub)" ;;
  ls) if [ "$2" = --global ]; then entries "$st/installed" "$st/global-extra"; else entries "$st/installed"; fi ;;
  settings)
    if [ "$2" = get ]; then cat "$st/auto_prune" 2>/dev/null || echo true; exit 0; fi
    log "$@"
    [ "$3" != upgrade.auto_prune ] || echo "$4" >"$st/auto_prune" ;;
  use)
    log "$@"
    spec="${!#}"
    [ "${MISE_FAIL-}" != "$spec" ] || exit 3
    k="$(key "$spec")"
    mkdir -p "$st/version" "$st/requested" "$st/versions"
    version="${spec##*@}"; [ "$version" != "$spec" ] || version=1.0.0
    grep -qxF -- "$k" "$st/installed" 2>/dev/null || echo "$k" >>"$st/installed"
    printf '%s\n' "$version" >"$st/version/${k//\//--}"
    { printf '%s\n' "$version"; cat "$st/versions/${k//\//--}" 2>/dev/null || true; } | awk '!seen[$0]++' >"$st/versions/${k//\//--}.new"
    mv "$st/versions/${k//\//--}.new" "$st/versions/${k//\//--}"
    printf '%s\n' "$([ "$version" = 1.0.0 ] && echo latest || echo "$version")" >"$st/requested/${k//\//--}"
    mkdir -p "$(dir "$spec")" ;;
  uninstall)
    log "$@"
    k="$3"
    # grep exits 1 when no key is left, which is an answer; 2 is a failure.
    s=0; grep -vxF -- "$k" "$st/installed" >"$st/installed.new" || s=$?
    [ $s -le 1 ] || exit 90
    mv "$st/installed.new" "$st/installed"
    rm -f "$st/version/${k//\//--}" "$st/requested/${k//\//--}" "$st/versions/${k//\//--}"
    rm -rf "$(dir "$k")" ;;
  ls-remote)
    k="$(key "$2")"
    if [ -f "$st/remote/${k//\//--}" ]; then cat "$st/remote/${k//\//--}"; else printf '0.9.0\n1.0.0\n2.0.0\n'; fi ;;
  outdated)
    if [ "${2-}" = --bump ] && [ -f "$st/outdated.json" ]; then cat "$st/outdated.json"; else printf '{}\n'; fi
    [ "${MISE_FAIL-}" != outdated ] || exit 3 ;;
  where) dir "$2"; echo ;;
  which)
    if [ -f "$st/which/$2" ]; then cat "$st/which/$2"; exit 0; fi
    printf 'mise ERROR %s is not a mise bin. Perhaps you need to install it first.\n' "$2" >&2
    exit 1 ;;
  x)
    # What a step run through a tool leaves: a gem's executable only
    # under mise's ruby, and Composer's global bin-dir and launcher.
    log "$@"
    while [ "$1" != -- ]; do shift; done
    shift
    mkdir -p "$st/which"
    case "$*" in
      # rails is a metapackage: its rails executable belongs to railties,
      # so only uninstalling railties takes the command away.
      "gem install rails "*)
        printf '%s/installs/ruby/bin/rails\n' "$MISE_DATA_DIR" >"$st/which/rails"
        echo rails >"$st/which/.owner-railties" ;;
      "gem uninstall "*)
        for g; do
          [ -f "$st/which/.owner-$g" ] || continue
          rm -f "$st/which/$(cat "$st/which/.owner-$g")" "$st/which/.owner-$g"
        done ;;
      "composer global config bin-dir "*) echo "$5" >"$st/composer-bin" ;;
      "composer global require laravel/installer")
        bin="$(cat "$st/composer-bin" 2>/dev/null || echo "$HOME/.config/composer/vendor/bin")"
        mkdir -p "$bin"; : >"$bin/laravel" ;;
      "composer global remove laravel/installer")
        bin="$(cat "$st/composer-bin" 2>/dev/null || echo "$HOME/.config/composer/vendor/bin")"
        rm -f "$bin/laravel" ;;
    esac ;;
  *) log "$@" ;;
esac
EOF
chmod +x "$stubs"/*
# grep and tr for the stub mise alone.
for tool in grep tr awk; do ln -s -- "$(command -v "$tool")" "$tools/$tool"; done

printf 'NAME="Arch Linux"\nID=arch\n' >"$tmp/os-release"
log="$tmp/log"; home="$tmp/home"; cfg="$tmp/cfg"; state="$tmp/mise-state"; data="$tmp/mise-data"
plugin="$repo/shell/plugins/vgs.devtools"
lines() { printf '%s\n' "$@"; }

# A fresh world: an empty HOME, mise state and log.
reset_world() {
  rm -rf -- "$home" "$state" "$data" "$log" "$cfg"
  mkdir -p "$home" "$state" "$data" "$cfg"
  : >"$log"
}

# in_world [VAR=VALUE...] -- WORDS...: WORDS in the stub world with the
# fixture os-release. ENGINE_TTY=pty runs them on a pseudo-terminal, none
# with no controlling terminal, and plain (the default) with neither.
# Output lands in $tmp/out, stripped of carriage returns, the exit status
# in $status.
in_world() {
  local extra=() cmd words
  while [[ $1 != -- ]]; do extra+=("$1"); shift; done
  shift
  words=(env -i PATH="$stubs:$tools" HOME="$home" XDG_CONFIG_HOME="$cfg" XDG_RUNTIME_DIR="$rt_empty"
    LC_ALL=C LOG="$log" MISE_STATE="$state" MISE_DATA_DIR="$data" STUB_MACHINE="${MACHINE:-x86_64}"
    GUM_OFFERED="$tmp/offered" VGS_TEST_RUN=1 TMPDIR="$tmp" "${extra[@]}" "$@")
  status=0
  case "${ENGINE_TTY:-plain}" in
    pty)
      cmd="$(printf '%q ' "${words[@]}")"
      SHELL="$BASH" timeout 60 unshare -rm sh -c 'mount --bind "$1" /etc/os-release && shift && exec "$@"' sh "$tmp/os-release" \
        "$script_bin" -qec "$cmd" /dev/null </dev/null >"$tmp/out.raw" 2>&1 || status=$? ;;
    none)
      timeout 60 unshare -rm sh -c 'mount --bind "$1" /etc/os-release && shift && exec setsid -w "$@"' sh "$tmp/os-release" \
        "${words[@]}" </dev/null >"$tmp/out.raw" 2>&1 || status=$? ;;
    plain)
      timeout 60 unshare -rm sh -c 'mount --bind "$1" /etc/os-release && shift && exec "$@"' sh "$tmp/os-release" \
        "${words[@]}" </dev/null >"$tmp/out.raw" 2>&1 || status=$? ;;
  esac
  tr -d '\r' <"$tmp/out.raw" >"$tmp/out"
}
# engine PLUGIN_DIR [VAR=VALUE...] -- ARGS: the plugin's engine against
# this repository's tree, as `devtools --tree <repo> ARGS`.
engine() {
  local at="$1" extra=()
  shift
  while [[ $1 != -- ]]; do extra+=("$1"); shift; done
  shift
  in_world "${extra[@]}" -- "$node_bin" "$at/bin/devtools" --tree "$repo" "$@"
}
# tui PLUGIN_DIR SCRIPT [VAR=VALUE...] -- ARGS: the plugin's TUI script
# tui/SCRIPT as the presenter runs it, with VGS_TUI_LIB this repository's
# library and VGS_PLUGIN_DIR the plugin.
tui() {
  local at="$1" script="$2" extra=()
  shift 2
  while [[ $1 != -- ]]; do extra+=("$1"); shift; done
  shift
  in_world VGS_TUI_LIB="$repo/bin/lib/tui.sh" VGS_PLUGIN_DIR="$at" "${extra[@]}" -- "$at/tui/$script" "$@"
}
out_has() { grep -qF -- "$1" "$tmp/out"; }
log_is() { [[ "$(cat "$log")" == "$1" ]] || { printf '    log:\n%s\n    want:\n%s\n' "$(cat "$log")" "$1"; return 1; }; }
list_has() { json_is "$tmp/out" "$1"; }

# Each row takes the plugin copy it runs and answers 0 when every
# expectation holds; the named checks report each expectation.
row_arch() { # PLUGIN
  reset_world
  MACHINE=aarch64 engine "$1" -- list --json
  [[ $status == 0 ]] && list_has 'd["machine"] == "aarch64" and "t3code" not in [r["id"] for r in d["sections"]["apps"]] and "herdr" in [r["id"] for r in d["sections"]["apps"]]'
}
row_foreign() { # PLUGIN
  reset_world
  mkdir -p "$home/.local/bin"
  printf '#!/bin/sh\n# the owner'"'"'s own wrapper\nexec agent-cli claude "$@"\n' >"$home/.local/bin/claude"
  cp -- "$home/.local/bin/claude" "$tmp/claude.orig"
  engine "$1" -- launchers refresh
  [[ $status == 0 ]] && cmp -s "$home/.local/bin/claude" "$tmp/claude.orig" && out_has "launcher=foreign command=claude path=$home/.local/bin/claude"
}
row_install_order() { # PLUGIN
  reset_world
  ENGINE_TTY=pty engine "$1" -- install ruby
  [[ $status == 0 ]] && log_is "$(lines \
    "mise [settings] [set] [upgrade.auto_prune] [false] {age=0}" \
    "pacman [-S] [--needed] [--] [libyaml]" \
    "mise [settings] [set] [ruby.compile] [false] {age=0}" \
    "mise [settings] [add] [idiomatic_version_file_enable_tools] [ruby] {age=0}" \
    "mise [use] [-g] [ruby] {age=0}")"
}
# VSCode's shipped AUR row enters the shared owner through the real engine.
# The shared package world replays recorded builds without installing them.
row_package_failures() { # PLUGIN
  unshare -rm sh -c 'mount --bind "$1" /etc/os-release && shift && exec "$@"' sh "$tmp/os-release" \
    "$node_bin" - "$repo" "$1" "$tmp" "$stubs/mise" <<'PROOF'
const fs=require("node:fs"),path=require("node:path"),cp=require("node:child_process"),assert=require("node:assert/strict");
const [repo,plugin,scratch,mise]=process.argv.slice(2),{create}=require(path.join(repo,"scripts/fixtures/pkg-review/world.js"));
for(const [kind,transcript,retryCount] of [["check-only","paru-check-only",1],["ordinary","paru-build-fail",0]]){
 const root=fs.mkdtempSync(path.join(scratch,"devtools-package-"));
 try{
  const w=create(root,{choices:["Install without review","Stop"],agents:false});
  fs.symlinkSync(mise,path.join(root,"tools/mise"));
  fs.mkdirSync(path.join(root,"mise-state"));
  fs.writeFileSync(path.join(root,"build.json"),JSON.stringify({first:{transcript,status:1,base:"visual-studio-code-bin"}}));
  const env={...w.env,SHELL:"/usr/bin/bash",MISE_STATE:path.join(root,"mise-state"),MISE_DATA_DIR:path.join(root,"mise-data")};
  const argv=[process.execPath,path.join(plugin,"bin/devtools"),"--tree",repo,"install","vscode"];
  const command=argv.map(s=>"'"+s.replaceAll("'","'\\''")+"'").join(" ");
  const r=cp.spawnSync("/usr/bin/script",["-qec",command,"/dev/null"],{env,encoding:"utf8",timeout:30000});
  assert.equal(r.status,1,kind+": "+r.stdout+r.stderr);
  const calls=w.calls(),offers=calls.filter(c=>c.kind==="offer"),built=calls.filter(c=>c.kind==="mutation");
  assert.equal(offers[0].choice,"Install without review",kind);
  assert.equal(built.length,1,kind+": no automatic retry");
  assert.equal(built[0].name,"paru",kind);
  assert.deepEqual(built[0].args.slice(0,3),["--review","--nosudoloop","--fm"],kind);
  assert.ok(path.isAbsolute(built[0].args[3]),kind+": file-manager executable");
  assert.equal(built[0].args[4],"--makepkg",kind);
  assert.ok(path.isAbsolute(built[0].args[5]),kind+": build guard executable");
  assert.deepEqual(built[0].args.slice(6),["--nofailfast","--batchinstall","-S","--needed","--","visual-studio-code-bin"],kind);
  assert.ok(calls.indexOf(offers[0])<calls.indexOf(built[0]),kind+": admission precedes the build");
  const retry=offers.filter(c=>c.offered.includes("Try again without tests"));
  assert.equal(retry.length,retryCount,kind);
  if(retryCount){
   assert.equal(retry[0].selected,"Stop",kind);
   assert.equal(retry[0].choice,"Stop",kind);
   assert.ok(calls.indexOf(retry[0])>calls.indexOf(built[0]),kind);
  }
  const listed=cp.spawnSync(process.execPath,[path.join(plugin,"bin/devtools"),"--tree",repo,"list","--json"],{env,encoding:"utf8",timeout:30000});
  assert.equal(listed.status,0,kind+": "+listed.stdout+listed.stderr);
  const row=JSON.parse(listed.stdout).sections.editors.find(r=>r.id==="vscode");
  assert.equal(row.installed,false,kind+": failed install leaves the present probe absent");
  assert.deepEqual(row.actions,["install"],kind);
  assert.notEqual(row.failed,null,kind+": the wrapper records the package failure");
  console.log("package-route-proof: "+JSON.stringify({route:"devtools-aur",kind,status:r.status,retryOffered:retry.length===1,installed:row.installed,failed:row.failed!==null,calls:calls.filter(c=>["offer","credential","mutation"].includes(c.kind))}));
 }finally{fs.rmSync(root,{recursive:true,force:true});}
}
PROOF
}
row_rails_install() { # PLUGIN: the rails command exists only under mise's ruby
  reset_world
  ENGINE_TTY=pty engine "$1" -- install rails
  [[ $status == 0 ]] && log_is "$(lines \
    "mise [settings] [set] [upgrade.auto_prune] [false] {age=0}" \
    "pacman [-S] [--needed] [--] [libyaml]" \
    "mise [settings] [set] [ruby.compile] [false] {age=0}" \
    "mise [settings] [add] [idiomatic_version_file_enable_tools] [ruby] {age=0}" \
    "mise [use] [-g] [ruby] {age=0}" \
    "mise [x] [ruby] [--] [gem] [install] [rails] [--no-document] {age=0}")"
}
row_rails_update() { # PLUGIN: after row_rails_install
  : >"$log"
  ENGINE_TTY=pty engine "$1" -- update rails
  [[ $status == 0 ]] && log_is "$(lines \
    "mise [up] [ruby] {age=0}" \
    "mise [x] [ruby] [--] [gem] [install] [rails] [--no-document] {age=0}")"
}
row_rails_remove_kept() { # PLUGIN: rails installed, and with it ruby, which stays
  row_rails_install "$plugin" || return 1
  : >"$log"
  ENGINE_TTY=pty engine "$1" -- remove rails
  [[ $status == 0 ]] && out_has "devtools: kept=ruby reason=declared-by-installed-row" && log_is \
    "mise [x] [ruby] [--] [gem] [uninstall] [rails] [railties] [--all] [--executables] [--ignore-dependencies] {age=0}"
}
# The rows remove offers with claude installed: the catalog row by id and
# the other tool by --mise and its key, and no row it cannot remove.
row_targets() { # PLUGIN
  reset_world
  printf 'claude\ngithub:owner/extra\n' >"$state/installed"
  engine "$1" -- targets remove
  [[ $status == 0 ]] && [[ "$(cat "$tmp/out")" == "$(lines "Claude Code · Agents"$'\t'"claude" "github:owner/extra · Other tools"$'\t'"--mise"$'\t'"github:owner/extra")" ]]
}
# The install entry opened with no row offers the absent rows and installs
# the one picked, which is not the first offered.
row_picker() { # PLUGIN
  reset_world
  echo false >"$state/auto_prune"
  ENGINE_TTY=pty tui "$1" install.sh GUM_PICK="Codex · Agents" --
  [[ $status == 0 ]] && grep -qxF "Claude Code · Agents" "$tmp/offered" && log_is "mise [use] [-g] [codex] {age=0}"
}
row_remove_mirror() { # PLUGIN: after row_install_order's install
  : >"$log"
  ENGINE_TTY=pty engine "$1" -- remove ruby
  [[ $status == 0 ]] && log_is "$(lines \
    "mise [uninstall] [--all] [ruby] {age=0}" \
    "mise [rm] [-g] [ruby] {age=0}" \
    "pacman [-Rns] [--] [libyaml]")"
}
# The only eligible update is cmux, whose catalog id differs from its mise
# key. Claude is pinned, Codex is current, OpenCode has the same version
# and Gemini is absent. The Node.js folder has no known version.
update_all_world() {
  reset_world
  mkdir -p "$state/version" "$state/requested" "$state/versions"
  mkdir -p "$data/installs/node"
  printf 'claude\ncodex\nopencode\ngithub:manaflow-ai/cmux-v2\n' >"$state/installed"
  printf '2.0.0\n' >"$state/version/claude"
  printf '2.0.0\n' >"$state/versions/claude"
  printf '2.0.0\n' >"$state/requested/claude"
  printf 'latest\n' >"$state/requested/codex"
  printf '%s\n' '{"claude":{"latest":"3.0.0"},"opencode":{"latest":"1.0.0"},"github:manaflow-ai/cmux-v2":{"latest":"2.0.0"},"gemini":{"latest":"2.0.0"},"node":{"latest":"2.0.0"}}' >"$state/outdated.json"
}
row_update_all_skips_pinned() { # PLUGIN
  update_all_world
  ENGINE_TTY=pty engine "$1" -- update-all
  [[ $status == 0 && $(cat "$tmp/out") == "$(lines 'devtools: update-all count=1' cmux)" && ! -s $log ]] || return 1
  ENGINE_TTY=pty engine "$1" -- update-all --yes
  [[ $status == 0 ]] && log_is "$(lines "mise [settings] [set] [upgrade.auto_prune] [false] {age=0}" "mise [up] [github:manaflow-ai/cmux-v2] {age=0}")"
}
row_update_all_current() { # PLUGIN
  reset_world
  printf 'codex\n' >"$state/installed"
  ENGINE_TTY=pty engine "$1" -- update-all
  [[ $status == 0 && $(cat "$tmp/out") == 'devtools: update-all count=0' && ! -s $log ]] || return 1
  printf '%s\n' '{"codex":{"latest":""}}' >"$state/outdated.json"
  ENGINE_TTY=pty engine "$1" -- update-all --yes
  [[ $status == 0 && ! -s $log ]]
}
row_update_all_failed_lookup() { # PLUGIN
  update_all_world
  local args
  for args in "" --yes; do
    ENGINE_TTY=pty engine "$1" MISE_FAIL=outdated -- update-all ${args:+"$args"}
    [[ $status == 1 && ! -s $log ]] && out_has 'mise=failed args=outdated,--bump,--json exit=3' || return 1
  done
  printf 'broken\n' >"$state/outdated.json"
  ENGINE_TTY=pty engine "$1" -- update-all --yes
  [[ $status == 1 && ! -s $log ]] && out_has 'mise=unparseable args=outdated,--bump,--json' || return 1
  ENGINE_TTY=pty engine "$1" MISE_FAIL=outdated -- update codex
  [[ $status == 0 ]] && log_is "$(lines "mise [settings] [set] [upgrade.auto_prune] [false] {age=0}" "mise [up] [codex] {age=0}")"
}
row_rollback_older() { # PLUGIN
  reset_world
  mkdir -p "$state/version" "$state/requested" "$state/versions" "$state/remote"
  printf 'claude\n' >"$state/installed"
  printf '2.0.0\n' >"$state/version/claude"
  printf '2.0.0\n1.0.0\n' >"$state/versions/claude"
  printf '1.0.0\n2.0.0\n' >"$state/remote/claude"
  ENGINE_TTY=pty engine "$1" -- rollback claude
  [[ $status == 0 ]] && log_is "$(lines "mise [settings] [set] [upgrade.auto_prune] [false] {age=0}" "mise [use] [-g] [claude@1.0.0] {age=0}")"
}
row_failed_record() { # PLUGIN
  reset_world
  mkdir -p "$state/version" "$state/requested" "$state/versions" "$state/remote"
  printf 'claude\n' >"$state/installed"
  printf '1.0.0\n' >"$state/version/claude"
  printf '2.0.0\n' >"$state/remote/claude"
  ENGINE_TTY=pty engine "$1" MISE_FAIL=claude@2.0.0 -- use claude 2.0.0
  engine "$1" -- list --json
  list_has '[r["failed"] is not None for r in d["sections"]["agents"] if r["id"] == "claude"] == [True]'
}
row_plain_prompt() { ! grep -qF -- "devtools: failure-kept-open" "$1/tui/devtools.sh"; }

reset_world
engine "$plugin" -- list --json
check "list exits 0" test "$status" == 0
check "list names the machine, mise and the primary manager" list_has 'd["machine"] == "x86_64" and d["mise"] == {"present": True, "version": "2026.9.9"} and d["manager"] == "pacman"'
check "list holds every section" list_has 'sorted(d["sections"]) == sorted(["agents","apps","tools","envs","editors","terminals","databases"])'
check "an x86_64-only row shows on x86_64" list_has '"t3code" in [r["id"] for r in d["sections"]["apps"]]'
check "an absent row offers install" list_has '[r for r in d["sections"]["agents"] if r["id"] == "claude"][0]["actions"] == ["install"]'
check "a row with channels lists its default first" list_has '[r for r in d["sections"]["apps"] if r["id"] == "herdr"][0]["channels"] == ["stable", "preview"]'
check "no container runtime offers no database install" list_has 'all(r["actions"] == [] for r in d["sections"]["databases"])'

check "an x86_64-only row is hidden on an aarch64 fixture, and others stay" row_arch "$plugin"
MACHINE=aarch64 ENGINE_TTY=pty engine "$plugin" -- install t3code
check "install of a row built for another machine is refused" out_has "devtools: refused: id=t3code arch=aarch64 reason=unsupported"
check "that refusal runs nothing" log_is ""

check "install runs packages, settings, then mise use, after auto_prune" row_install_order "$plugin"
check "the present probe holds after install" test -d "$data/installs/ruby"
engine "$plugin" -- list --json
check "the installed row reads installed from mise with update and remove" list_has '[(r["installed"], r["origin"], r["version"], r["actions"]) for r in d["sections"]["envs"] if r["id"] == "ruby"] == [(True, "mise", "1.0.0", ["update", "remove"])]'
ENGINE_TTY=pty engine "$plugin" -- install ruby
check "a second install is refused as installed" out_has "devtools: refused: id=ruby state=installed"
check "remove takes back the tool, then the packages, in install's reverse" row_remove_mirror "$plugin"
check "the present probe no longer holds after remove" test ! -e "$data/installs/ruby"
check "AUR package failures preserve wrapper status and post-install state with only an explicit Stop-first check retry" row_package_failures "$plugin"

# rails: its command lives only under mise's ruby, update installs the
# current gem again, and remove takes the gem back while ruby stays.
check "install of rails ends with its command found through mise" row_rails_install "$plugin"
engine "$plugin" -- list --json
check "list reads rails installed from mise, with update and remove" list_has '[(r["installed"], r["origin"], r["actions"]) for r in d["sections"]["envs"] if r["id"] == "rails"] == [(True, "mise", ["update", "remove"])]'
check "update runs mise up, then the postInstall steps again" row_rails_update "$plugin"
check "remove takes back the rails gem through postRemove while ruby stays" row_rails_remove_kept "$plugin"
engine "$plugin" -- list --json
check "rails lists absent and ruby installed after that removal" list_has '[(r["id"], r["installed"]) for r in d["sections"]["envs"] if r["id"] in ("ruby", "rails")] == [("ruby", True), ("rails", False)]'

# laravel: Composer's global bin-dir is set before the installer lands, so
# its launcher is at the row's probe; remove takes the installer back first.
reset_world
echo false >"$state/auto_prune"
php="github:nunomaduro/static-php-builds"
ENGINE_TTY=pty engine "$plugin" -- install laravel
check "install of laravel sets Composer's bin-dir before requiring the installer" log_is "$(lines \
  "mise [use] [-g] [$php] {age=0}" \
  "mise [use] [-g] [node] {age=0}" \
  "mise [x] [$php] [--] [composer] [global] [config] [bin-dir] [$home/.local/bin] {age=0}" \
  "mise [x] [$php] [--] [composer] [global] [require] [laravel/installer] {age=0}")"
check "the laravel install ends with its probe holding" test "$status" == 0
: >"$log"
ENGINE_TTY=pty engine "$plugin" -- remove laravel
# Its install made the php and node rows read installed, so their tools stay.
check "remove of laravel takes the installer back" log_is "mise [x] [$php] [--] [composer] [global] [remove] [laravel/installer] {age=0}"
check "remove of laravel keeps the tools the php and node rows hold" out_has "devtools: kept=node reason=declared-by-installed-row"
check "the laravel removal ends with its probe gone" test "$status" == 0

# auto_prune is set once: a later install leaves it.
reset_world
echo false >"$state/auto_prune"
ENGINE_TTY=pty engine "$plugin" -- install claude
check "install with auto_prune already false leaves it and uses the package" log_is "mise [use] [-g] [claude] {age=0}"
check "install writes no launcher without --launchers" test ! -e "$home/.local/bin/claude"
: >"$log"
ENGINE_TTY=pty engine "$plugin" -- update claude --launchers
check "update runs mise up on the row's key without the cooldown" log_is "mise [up] [claude] {age=0}"
check "update --launchers writes the row's launcher" out_has "launcher=written command=claude"
check "the launcher carries VGS's mark and installs on first run" grep -qxF "mise where 'claude' >/dev/null 2>&1 || mise use -g --quiet 'claude' || exit 1" "$home/.local/bin/claude"
: >"$log"
ENGINE_TTY=pty engine "$plugin" -- remove claude
check "remove of a package row uninstalls and forgets its key" log_is "$(lines "mise [uninstall] [--all] [claude] {age=0}" "mise [rm] [-g] [claude] {age=0}")"
check "remove deletes the launcher VGS wrote" out_has "launcher=removed command=claude"

# An exec row: installed with an empty bin_path=, its launcher written
# whatever the setting, running the exec file under mise's root.
reset_world
echo false >"$state/auto_prune"
ENGINE_TTY=pty engine "$plugin" -- install cursor
check "an exec row installs with an empty bin_path=" log_is "mise [use] [-g] [cursor-agent[bin_path=]] {age=0}"
check "an exec row gets its launcher without --launchers" out_has "launcher=written command=cursor-agent"
check "the exec launcher runs the exec file under mise's root" grep -qxF "exec \"\$root\"/'dist-package/cursor-agent' \"\$@\"" "$home/.local/bin/cursor-agent"
engine "$plugin" -- launchers remove
check "launchers remove keeps an installed exec row's launcher" test -e "$home/.local/bin/cursor-agent"

check "launchers refresh leaves the owner's file untouched" row_foreign "$plugin"
check "launchers refresh writes the other rows' launchers" out_has "launcher=written command=codex"
printf '#!/bin/sh\n%s\n' "# vgs.devtools launcher" >"$home/.local/bin/retired-tool"
engine "$plugin" -- launchers refresh
check "launchers refresh retires a VGS launcher no row offers" out_has "launcher=retired command=retired-tool"
engine "$plugin" -- launchers remove
check "launchers remove deletes VGS's launchers" test ! -e "$home/.local/bin/codex"
check "launchers remove keeps the owner's file" cmp -s "$home/.local/bin/claude" "$tmp/claude.orig"

# Other tools: what the global config declares and no row does.
reset_world
printf 'claude\ngithub:owner/extra\n' >"$state/installed"
echo false >"$state/auto_prune"
engine "$plugin" -- list --json
check "other lists the global tool no row declares, alone" list_has 'd["other"] == [{"id": "github:owner/extra", "installed": True, "version": "1.0.0", "actions": ["update", "remove"]}]'
ENGINE_TTY=pty engine "$plugin" -- update --mise github:owner/extra
check "update --mise runs mise up on the key" log_is "mise [up] [github:owner/extra] {age=0}"
ENGINE_TTY=pty engine "$plugin" -- remove --mise claude
check "remove --mise refuses a key a row declares" out_has "devtools: refused: mise-tool=claude reason=not-other"
reset_world
cmux_key='github:manaflow-ai/cmux-v2'
mkdir -p "$state/version" "$state/requested" "$state/versions" "$state/remote"
printf '%s\n' "$cmux_key" >"$state/installed"
printf 'nightly\n' >"$state/requested/${cmux_key//\//--}"
printf '1.0.0\n' >"$state/version/${cmux_key//\//--}"
printf '1.0.0\n' >"$state/versions/${cmux_key//\//--}"
printf '1.0.0\n2.0.0\n' >"$state/remote/${cmux_key//\//--}"
engine "$plugin" -- list --json
check "a requested channel is not pinned" list_has '[(r["requested"], r["pinned"], r["actions"]) for r in d["sections"]["apps"] if r["id"] == "cmux"] == [("nightly", False, ["update", "remove"])]'
: >"$log"
ENGINE_TTY=pty engine "$plugin" -- use cmux 2.0.0
check "use drops the channel version before adding the chosen version" log_is "$(lines "mise [settings] [set] [upgrade.auto_prune] [false] {age=0}" "mise [use] [-g] [github:manaflow-ai/cmux-v2[matching_regex=linux-x64\.zip,rename_exe=cmux]@2.0.0] {age=0}")"

# Versions, rollback, Update all and failed records.

check "update-all plans and updates only the eligible outdated row" row_update_all_skips_pinned "$plugin"
check "update-all counts zero and changes nothing when tools are current" row_update_all_current "$plugin"
check "failed lookups stop update-all and leave individual updates available" row_update_all_failed_lookup "$plugin"
check "rollback switches to the newest older installed version" row_rollback_older "$plugin"
check "a failed use is reported in the next list" row_failed_record "$plugin"
# Where a change may run.
reset_world
ENGINE_TTY=none engine "$plugin" -- install claude
check "install without a terminal is refused" out_has "devtools: refused: install=no-terminal"
ENGINE_TTY=pty engine "$plugin" VGSHELL_RUNNER_PID=1 -- install claude
check "install in a process the shell started is refused" out_has "devtools: refused: caller=shell verb=install"
check "neither refusal runs anything" log_is ""
ENGINE_TTY=pty engine "$plugin" -- install claude --channel preview
check "a channel the row does not offer is refused" out_has "devtools: refused: channel=preview id=claude offers=none"
ENGINE_TTY=pty engine "$plugin" -- install no-such-row
check "an unknown id is refused" out_has "devtools: refused: id=no-such-row reason=unknown"
engine "$plugin" -- list
check "list without --json is a bad invocation" test "$status" == 2
engine "$plugin" -- measure-status
check "measure-status is not a product engine verb" test "$status" == 2

# The targets a picker offers.
check "targets lists what remove takes for each row it offers" row_targets "$plugin"
engine "$plugin" -- targets list
check "targets of a verb the TUI does not run is a bad invocation" test "$status" == 2

# The floating TUI scripts: each entry script runs devtools.sh with its
# verb, which hands a row to the engine of the copy it runs from, against
# the tree VGS_TUI_LIB lies in, or offers the rows the verb takes.
reset_world
echo false >"$state/auto_prune"
ENGINE_TTY=pty tui "$plugin" install.sh -- claude
check "the install entry installs the row it is handed" log_is "mise [use] [-g] [claude] {age=0}"
ENGINE_TTY=pty tui "$plugin" install.sh -- claude
check "a tool refusal shows the result without diagnostic keys" out_has "This tool is already installed."
check "a tool refusal leaves no action log" test ! -e "$home/.local/state/vgshell/devtools/actions.log"
check "a plain install-launch failure keeps the terminal open" row_plain_prompt "$plugin"
reset_world
echo false >"$state/auto_prune"
ENGINE_TTY=pty engine "$plugin" -- install claude
engine "$plugin" VGS_TUI_LIB="$repo/bin/lib/tui.sh" -- launchers refresh
check "launcher results use plain messages" out_has "Created the launcher for claude."
check "launcher diagnostics stay out of the presenter output" test "$(grep -c 'launcher=' "$tmp/out" || true)" == 0
check "launcher results leave no action log" test ! -e "$home/.local/state/vgshell/devtools/actions.log"
: >"$log"
ENGINE_TTY=pty tui "$plugin" update.sh -- claude
check "the update entry updates the row it is handed" log_is "mise [up] [claude] {age=0}"
: >"$log"
ENGINE_TTY=pty tui "$plugin" remove.sh -- claude
check "the remove entry removes the row it is handed" log_is "$(lines "mise [uninstall] [--all] [claude] {age=0}" "mise [rm] [-g] [claude] {age=0}")"
check "an entry opened with no row installs the row picked" row_picker "$plugin"
check "the picker offers no row the verb does not take" test "$(grep -c -F "Other tools" "$tmp/offered" || true)" == 0
reset_world
echo false >"$state/auto_prune"
printf 'github:owner/extra\n' >"$state/installed"
ENGINE_TTY=pty tui "$plugin" update.sh GUM_PICK="github:owner/extra · Other tools" --
check "the update picker updates an other mise tool by its key" log_is "mise [up] [github:owner/extra] {age=0}"
: >"$log"
ENGINE_TTY=pty tui "$plugin" install.sh GUM_STATUS=1 --
check "leaving the filter with Esc exits 0" test "$status" == 0
check "leaving the filter runs nothing" log_is ""
ENGINE_TTY=pty tui "$plugin" install.sh GUM_STATUS=130 --
check "a Ctrl-C in the filter exits 130" test "$status" == 130
ENGINE_TTY=pty tui "$plugin" install.sh GUM_PICK="Not offered" --
check "a pick the filter was not offered is refused" out_has "This tool is unavailable. Open Dev Tools and choose another tool."
check "that refusal runs nothing" log_is ""
check "an unlisted pick leaves no action log" test ! -e "$home/.local/state/vgshell/devtools/actions.log"
tui "$plugin" devtools.sh -- list --json
check "the TUI script refuses a verb it does not run" out_has "This tool action is invalid. Open the action from Dev Tools."
in_world -- "$plugin/tui/install.sh" claude
check "the TUI script outside the presenter is refused" out_has "devtools: refused: tui=missing"
check "that refusal exits 2" test "$status" == 2

# A database removal must answer the data-loss question once, whether the
# row was picked, passed to the TUI, or passed to the engine directly.
row_database_keep() { # PLUGIN
  reset_world
  rm -f -- "$tmp/offered.choice"
  ENGINE_TTY=pty tui "$1" remove.sh GUM_CHOICE=Keep -- mysql
  [[ $status == 130 && ! -s $log ]] && out_has "Nothing was deleted."
}

cat >"$stubs/docker" <<'SH'
#!/bin/sh
case "$*" in
  'ps -a --format {{.Names}}') printf '%s\n' mysql8 postgres18 ;;
  'rm -f mysql8'|'rm -f postgres18') printf '%s\n' "$*" >>"$LOG" ;;
  *) exit 64 ;;
esac
SH
chmod +x "$stubs/docker"
check "Keep cancels database removal" row_database_keep "$plugin"
check "the question names the database and the irreversible loss" grep -qxF 'Delete MySQL and all its data? You cannot get the data back.' "$tmp/offered.choice"
check "Keep comes first and Delete comes second" test "$(tail -n 2 "$tmp/offered.choice" 2>/dev/null)" == "$(lines Keep Delete)"
check "Keep is the default" grep -qxF -- '--selected=Keep' "$tmp/offered.choice"
check "the chooser has no automatic timeout" grep -qxF -- '--timeout=0s' "$tmp/offered.choice"
for answer in escape interrupted closed empty unexpected unattended; do
  reset_world
  rm -f -- "$tmp/offered.choice"
  choice=Delete choice_status=0 unattended=""
  case "$answer" in
    escape) choice_status=1 ;;
    interrupted) choice_status=130 ;;
    closed) choice_status=129 ;;
    empty) choice="" ;;
    unexpected) choice=Yes ;;
    unattended) unattended=1 ;;
  esac
  ENGINE_TTY=pty engine "$plugin" GUM_CHOICE="$choice" GUM_CHOICE_STATUS="$choice_status" VGS_TUI_UNATTENDED="$unattended" -- remove mysql
  check "$answer cancels removal" test "$status" == 130
  check "$answer deletes nothing" test ! -s "$log"
  check "$answer explains the cancellation" out_has "Nothing was deleted."
done
check "unattended removal never asks" test ! -e "$tmp/offered.choice"
reset_world
ENGINE_TTY=pty tui "$plugin" remove.sh VGS_TUI_UNATTENDED=1 GUM_PICK="MySQL · Databases" GUM_CHOICE=Delete --
check "the unattended picker declines before asking" test "$status" == 130 -a ! -s "$log" -a ! -e "$tmp/offered.choice"
check "the unattended picker explains the cancellation" out_has "Nothing was deleted."
reset_world
ENGINE_TTY=pty tui "$plugin" remove.sh GUM_STATUS=1 --
check "leaving the removal picker deletes nothing" test "$status" == 0 -a ! -s "$log"
check "leaving the removal picker explains the cancellation" out_has "Nothing was deleted."
reset_world
ENGINE_TTY=pty tui "$plugin" remove.sh GUM_PICK="PostgreSQL · Databases" GUM_CHOICE=Delete --
check "the picker asks about the selected database" grep -qxF 'Delete PostgreSQL and all its data? You cannot get the data back.' "$tmp/offered.choice"
check "the picker asks once" test "$(grep -cxF choose "$tmp/offered.choice" 2>/dev/null || true)" == 1
check "Delete removes the selected database once" log_is "rm -f postgres18"

# The installer rows remove entire user directories, including custom
# toolchains and switches. Keep must stop the installer as well as rm.
for tool in rust ocaml; do
  reset_world
  # A mise-provided rustup can run the uninstaller without making this
  # row a system-managed installation, which the catalog cannot remove.
  mkdir -p "$data/bin"
  printf '#!/bin/sh\nprintf "rustup %%s\\n" "$*" >>"$LOG"\n' >"$data/bin/rustup"
  chmod +x "$data/bin/rustup"
  directory="$home/.rustup"
  [[ $tool != ocaml ]] || directory="$home/.opam"
  mkdir -p "$directory"
  printf 'work\n' >"$directory/own"
  ENGINE_TTY=pty tui "$plugin" remove.sh PATH="$data/bin:$stubs:$tools" GUM_CHOICE=Keep -- "$tool"
  check "Keep cancels $tool removal" test "$status" == 130
  check "Keep preserves $tool data" test -f "$directory/own"
  check "Keep runs no $tool uninstaller" test ! -s "$log"
  ENGINE_TTY=pty tui "$plugin" remove.sh PATH="$data/bin:$stubs:$tools" GUM_CHOICE=Delete -- "$tool"
  check "Delete removes $tool data" test "$status" == 0 -a ! -e "$directory"
  if [[ $tool == rust ]]; then
    check "Delete runs the Rust uninstaller once" log_is "rustup self uninstall -y"
  fi
done

# The keeps-packages control installs through the shipped engine, then
# removes through its copy.
row_remove_mirror_after_install() { row_install_order "$plugin" && row_remove_mirror "$1"; }
row_rails_update_after_install() { row_rails_install "$plugin" && row_rails_update "$1"; }

# Controls: each copy removes one rule, and the row that holds it must fail.
# control NAME FILE NEEDLE REPLACEMENT ROW: FILE relative to the plugin.
control() {
  local dir="$tmp/control-$1"
  cp -R -- "$plugin" "$dir"
  check "the $1 control's text occurs once in $2" \
    python3 -c 'import sys; sys.exit(0 if open(sys.argv[1]).read().count(sys.argv[2]) == 1 else 1)' "$plugin/$2" "$3"
  python3 -c 'import sys; p, a, b = sys.argv[1:]; s = open(p).read(); open(p, "w").write(s.replace(a, b))' "$dir/$2" "$3" "$4"
  check "the $1 mutant differs from $2" test "$(cmp -s "$plugin/$2" "$dir/$2"; echo $?)" == 1
  if "row_$5" "$dir" >/dev/null; then fail "the $1 mutant passes row $5"; else ok "the $1 mutant fails row $5"; fi
}
control overwrites-foreign bin/devtools '    if (state === "foreign") return launcherLine("foreign", row.command);' '' foreign
control ignores-arch CatalogLogic.js '    return !Array.isArray(row.arch) || listHas(row.arch, machine);' '    return true;' arch
control packages-last bin/devtools $'    if (row.packages !== undefined) {\n        const picked = PackageManagers.packageFor(row.packages, surveyed.found);' $'    if (false) {\n        const picked = PackageManagers.packageFor(row.packages, surveyed.found);' install_order
control ignores-package-failure bin/devtools '    if (r.status !== 0) refuse("step=failed exit=" + r.status);' '    if (false && r.status !== 0) refuse("step=failed exit=" + r.status);' package_failures
control no-mise-which bin/devtools '        for (const finder of [resolveCommand, miseWhich])' '        for (const finder of [resolveCommand])' rails_install
control update-skips-postinstall bin/devtools $'    runSteps((row.postInstall || []).map(step => stepArgv(catalog, step)), env);\n    verifyPresent(row);\n    if (spec !== null) settleLauncher(row, spec, launchers);' $'    verifyPresent(row);\n    if (spec !== null) settleLauncher(row, spec, launchers);' rails_update_after_install
control rails-only-postremove catalog.json $'"rails",\n            "railties",' '"rails",' rails_remove_kept
control skips-postremove bin/devtools '    runSteps((row.postRemove || []).map(step => stepArgv(catalog, step)), buildEnv(row));' '' rails_remove_kept
control targets-every-row bin/devtools '            if (row.actions.includes(verb)) lines.push(row.name' '            lines.push(row.name' targets
control picks-first tui/devtools.sh '  [[ ${labels[i]} == "$picked" ]] || continue' '  :' picker
control no-delete-confirmation bin/devtools '    if (!confirmRemoval(section, row)) return false;' '' database_keep
rm -- "$stubs/docker"
control keeps-packages bin/devtools $'            runPackages("remove", picked.manager,' $'            if (false) runPackages("remove", picked.manager,' remove_mirror_after_install
control update-all-pinned bin/devtools 'state.pinned = pinnedRequest(state.requested, installedVersions);' 'state.pinned = false;' update_all_skips_pinned
control update-all-current bin/devtools '&& typeof version === "string" && version !== "" && version !== state.version;' ';' update_all_current
control update-all-unknown-version bin/devtools '&& typeof state.version === "string" && state.version !== ""' '' update_all_skips_pinned
control update-all-same-version bin/devtools '&& version !== state.version;' ';' update_all_skips_pinned
control rollback-older bin/devtools 'const older = installedVersionsOf(entries).filter(v => compareVersions(v, active) < 0);' 'const older = installedVersionsOf(entries).filter(v => compareVersions(v, active) > 0);' rollback_older
control failed-record bin/devtools 'if (e instanceof Refusal && successId !== null) recordFailure(successId, e.first);' '' failed_record

if [[ $failures -gt 0 ]]; then echo "test-devtools: $failures failure(s)"; exit 1; fi
echo "test-devtools: ok"
