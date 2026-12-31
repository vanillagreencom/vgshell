# Dependency inventory

The dep-radar sweep reads this file: one row per pinned surface, as the dep-radar package's sweep sets out. Rule keys in the owner rules come from the dep-radar package's operating policy.

The overseer starts the reading: once a day it runs each row's upstream check, by the dependency pin check in the orch package's project instructions, whose source is `kendex.toml` `[skill-instructions].orch`.

This inventory holds the kendex release pin, the Quickshell engine pin, the screen task client, the two screen mirroring helpers and the local AI models. A later sweep adds the repository's other pinned surfaces under Phase 0's every-run rule, each with its upstream check.

## Surfaces

| Surface | Pin location | Upstream check | Refresh | Verify | Tier and playbook | Owner rules |
|---|---|---|---|---|---|---|
| kendex release for Debian and Fedora | `shell/Core/PackageManagers.js`, rows `deb-file` and `rpm-file`, the `kendex` entry of `files.releases` | `node scripts/kendex-pin.js`: exit 0 current, 1 behind, 2 ahead or refused, which needs the owner, and 77 unreadable, which is never a pass. The `scripts/kendex-pin.js` header owns these exits. | [§ kendex release pin](#kendex-release-pin) | The package-identity read of [§ kendex release pin](#kendex-release-pin) step 4, then `scripts/validate`, by its own selection ([D100](../decisions/D100-validation-selects-by-inputs.md)) | auto-with-fixes; Pinned runtime binary with SHA constants | `one-pr-per-surface`: one PR per surface. When the upstream check reports behind, the newest stable release it names becomes one pin-move item that moves both rows straight to it. Both rows stay on one version. The pinned SHA-256 stays the only trust point. |
| Quickshell engine | `packaging/arch/vgshell-quickshell/PKGBUILD` `pkgver`, the upstream release it builds on and any commits past it. The other recipes, `flake.nix`, `bin/lib/engine.js` and `scripts/check-packaging.js` `ENGINE_REVISION` pin the same commit, and `node scripts/check-packaging.js` judges their agreement. | `node scripts/engine-pin.js`: reads the newest release tag of the recipe's upstream repository and exits 0 current, 1 behind, 2 ahead or refused, which needs the owner, and 77 unreadable, which is never a pass. A pin at a commit past the newest release reads current. The `scripts/engine-pin.js` header owns these exits. | [§ Quickshell engine pin](#quickshell-engine-pin) | `scripts/validate`, by its own selection ([D100](../decisions/D100-validation-selects-by-inputs.md)), in the pin-move item | report, owner-decided; Patched vendor forks of large upstreams, with no script-gated sync | `report-never-auto`: the sweep reports a behind reading and never moves the pin. When the upstream check reports behind, the newest release it names becomes one pin-move item under the adoption rule of [distribution.md § Quickshell engine](../architecture/distribution.md#quickshell-engine), and the owner decides the move. `one-pr-per-surface`: one PR per surface. |
| Google Cast | [cast-helper v0.5.0](https://github.com/Conava/cast-helper/tree/v0.5.0), protocol 9 | `gh release view --repo Conava/cast-helper --json tagName`. A newer stable tag means behind. A failed read is unreadable. | [§ Screen mirroring helpers](#screen-mirroring-helpers) | Read the helper's `check` response offline, then test Google Cast with a TV. | report, owner-decided | `report-never-auto` because the helper captures the screen and sound. While the TV list is open, [discovery](https://github.com/Conava/cast-helper/blob/v0.5.0/upnp.go) sends SSDP to the home network and reads the descriptions of the devices that answer. `one-pr-per-surface`. |
| AirPlay | [doubletake v0.7.0](https://github.com/omarroth/doubletake/tree/v0.7.0) | `gh release view --repo omarroth/doubletake --json tagName`. A newer stable tag means behind. A failed read is unreadable. | [§ Screen mirroring helpers](#screen-mirroring-helpers) | Check the prompts and session messages, then test AirPlay with a TV. | report, owner-decided | `report-never-auto` because the helper captures the screen and sound and saves pairing credentials. `one-pr-per-surface`. |
| Screen task client for Jarvis | `shell/plugins/vgs.jarvis/artifacts.json` `screenTask`: the version, its commit, the archive's URL and SHA-256, and each program's SHA-256 | `gh release view --repo colonelpanic8/freefall --json tagName`: the pin is behind when the tag is newer than `v` and `screenTask.version`. A read that fails is unreadable, which is never a pass. | [§ Screen task client pin](#screen-task-client-pin) | `node scripts/test-jarvis-screen-task.js`, then the [live scenario set](#screen-task-client-pin) with `scripts/jarvis-selftest.sh --skydive INPUT --brain ID --out DIR` | auto-with-fixes; Pinned runtime binary with SHA constants | The vgshell overseer decides each move by the [VGS-2968 checks](https://linear.app/vanillagreen/issue/VGS-2968/jarviss-skydive-client-moves-from-0200-to-the-newest-stable-release). The overseer reports to Jarvis only a finding that stops the move or a new right the client asks for on the owner's computer. `one-pr-per-surface`: one PR per surface. |
| Local AI models for Jarvis | `shell/plugins/vgs.jarvis/artifacts.json` `localModels`: each row's library tag, the SHA-256 of its manifest, its files, its memory need and the oldest Ollama it runs on | For each row, `curl -sSf -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' https://registry.ollama.ai/v2/library/NAME/manifests/TAG \| sha256sum`, with NAME and TAG from `tag`: the pin is behind when the sum is not `version`. A read that fails is unreadable, which is never a pass. | [§ Local AI model pins](#local-ai-model-pins) | `python3 scripts/test-jarvis-setup.py`, then a measurement on a graphics card of each size. | report, owner-decided | `report-never-auto` because a new version needs a new memory and tool reading. `one-pr-per-surface`. |

## Refresh procedures

### Local AI model pins

A moved tag stops the setup of that model until its row changes: `setup-local` downloads only the files the row names.

1. Read the new manifest from the upstream check's address. Compare its license, its files and the `requires` value of its config with the row.
2. Measure the model with 32,768 tokens of context and one picture in the request: the highest card memory, the load time and ten requests with the Jarvis tools.
3. Update the row from the manifest and the measurement. Keep the rows in order of `need`, largest first.

### Screen mirroring helpers

The AUR packages can move ahead of the accepted release. Compare the new source against the accepted tag for changes to connections, commands, files and capture. For cast-helper, check the version, protocol, encoder and missing dependencies. For doubletake, check the code prompt on stdout, credential handling and the session messages on stderr against `shell/plugins/vgs.screen-mirroring/MirroringLogic.js`.

Run `node scripts/test-mirroring-logic.js` and the affected checks through `scripts/validate`. With the owner's approval, use one TV to verify picture and sound for ten minutes, both screen and window sharing, the lock, the TV remote, loss of connection, Stop and shell exit. For AirPlay, check first pairing and the saved permission on reconnect. Record the outcome before accepting the new version.

### kendex release pin

Run this when the upstream check reports behind, for the newest stable release `<V>` it prints as `newest=<V>`. The move goes straight to `<V>` and skips any release between the pin and `<V>`.

1. Download the release's four package files: the amd64 and arm64 deb and the x86_64 and aarch64 rpm, under the names the release publishes.
2. Take each file's SHA-256 from the downloaded file with `sha256sum`.
3. Check each SHA-256 equals the hex after the `sha256:` prefix of that asset's published `digest` in the release, `https://api.github.com/repos/vanillagreencom/kendex/releases/tags/v<V>`. A mismatch stops the move and becomes a report item.
4. Read each file's package identity with the reads `bin/lib/pkg-file.js` makes before it installs. For each deb, `dpkg-deb --field <file> Package Version Architecture` prints `Package: kendex`, `Version: <V>` and `Architecture: <arch>`. For each rpm, `rpm -qp --queryformat '%{NAME} %{VERSION} %{ARCH}\n' -- <file>` prints `kendex <V> <arch>`. `<arch>` is the asset's key in the row: `amd64` and `arm64` for the debs, `x86_64` and `aarch64` for the rpms. A host without `dpkg-deb` or `rpm` runs the read in a Debian or Fedora container with no network. A mismatch, or a read that cannot run, stops the move and becomes a report item.
5. In `shell/Core/PackageManagers.js`, update the `deb-file` and `rpm-file` rows together: the version, the url, each asset's file and SHA-256, and the digest-date comment above the rows.
6. In `scripts/test-vgshell-pkg-table.js`, move the version literals that equal the pin to `<V>` in the same change. Keep each literal that stands for a newer or an older installed version above or below `<V>`, and raise a newer literal past `<V>` when the move reaches it.
7. Run `node scripts/kendex-pin.js`, which then prints `status=current`, and the verify command.

### Quickshell engine pin

Run this in the pin-move item the owner approves, for the release `<V>` the upstream check prints as `newest=<V>`. The sweep reports a behind reading and does not run it. [distribution.md § Quickshell engine](../architecture/distribution.md#quickshell-engine) owns the shared pin, the local patches and the channel boundary.

1. Move the engine pin to the tag `v<V>`, or to a commit past it, on every channel that pins it. `node scripts/check-packaging.js` refuses a channel whose pin differs from its `ENGINE_REVISION`, so the move raises that constant too.
2. Reapply each local patch under `packaging/arch/vgshell-quickshell/` with no fuzz, as the recipe's `prepare()` does. Name each patch the item drops because upstream carries its fix.
3. Publish the engine candidate and raise the floor in the order [DEVELOPMENT.md § Release](../../DEVELOPMENT.md#release) gives.
4. Run `node scripts/engine-pin.js`, which then prints `status=current`, and the verify command.

### Screen task client pin

Run this in the pin-move item for the newest stable release `v<V>` that the upstream check prints.

1. Download `freefall-v<V>-linux-x86_64.tar.gz` and the release's published SHA-256, and check that they agree. A mismatch stops the move and becomes a report item.
2. Read what changed since the pinned commit in the lines the client prints, its options, its sign-in file, its calls to `hyprctl` and `grim`, and `freefall-wayland`'s release of held input. `backend/ScreenTask.js` reads and answers each of them.
   Before the build, record the reading on the item. Check what sends data out, reads the sign-in file or holds input. Stop on a finding or a new right and report it to Jarvis.
   Check every new or renamed input command against `INPUT` in `ScreenTask.js`. A missing name can let Jarvis repeat a task after the client has already acted.
3. Update `screenTask` in `artifacts.json`: the version, the commit, the URL, the archive's bytes and SHA-256, and the SHA-256 of each of the three programs. Update the version and commit in the header of `ScreenTask.js`.
4. Check offline that Stop ends input and capture, including on reconnect. Check that a report ends the client after either stop or hangup, and that each exit releases held input. The owner accepts a later step in the same batch as the finish and a brief error card with a close button at startup.
5. Run the verify command, `scripts/validate` and the live set in the nested test desktop. Use `scripts/jarvis-selftest.sh --skydive INPUT --brain ID --out DIR` with the inputs named in the script header. Read each turn's screen events, Skydive report and spoken answer. Compare timings with the previous pin. Stop the move if the client causes a failed request or acts outside the user's request.

The new version reaches a computer with the VGS release. Jarvis then says that the installed program is not the version it knows, and the user installs it again with Set up Skydive beside Skydive program, under Skydive on the Jarvis page's Settings tab.
