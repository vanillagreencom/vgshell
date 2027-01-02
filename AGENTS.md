# VGS

A Hyprland desktop shell built on Quickshell 0.3.1. A small fixed core starts the shell, talks to Hyprland, hosts surfaces and loads plugins. Surfaces and services are plugins.

## Commands

- `scripts/validate --list`: preview the affected checks; omit `--list` to run them. Exit 77 means a check could not run and is not a pass.
- `scripts/qml-smoke.sh --rows <row>,...`: run named rows in the nested sandbox, with the core rows and the rows they read.
- `bin/vgshell`: print the command list.

## Conventions

- No shim, fallback, alias or compatibility path. Follow [D107](docs/decisions/D107-format-change-ships-its-migration.md) for automatic in-place migrations; keep no old-form reader.
- Work targets `main`. PRs are optional and may merge immediately; direct pushes are welcome. There is no branch protection, merge queue or commit/push gate. Nightly validation reports only. Do not arm Kendex guards or wait for absent CI.
- Follow the VGS risk-based review and screenshot policy in the orch package's project instructions. The lane's done line names which applied and why.
- Request no bot review. Keep `REVIEW_GATE_MODE` in `kendex.settings.toml` at `off`.
- For validate-once, fix-round selection, result reuse and independent landings, follow [validation.md § Selection](docs/architecture/validation.md#selection) and [D100](docs/decisions/D100-validation-selects-by-inputs.md). Shared workflow gate requirements do not apply here.
- Signal only a PID you started or whose `/proc` cwd is in your worktree. Never signal a PID found by name or command-line search, or any agent session, including your own. Follow [runtime.md § Process](docs/architecture/runtime.md#process) for live-session safety.
- Before writing or changing code, load the code-quality skill. Before writing a plugin, load the vgs-plugin skill and follow its [validation-row requirements](.agents/skills/vgs-plugin/workflows/new-plugin.md).
- Before writing or changing Markdown or documentation HTML, load the docs-writing skill.
- Before writing or changing any text a person sees, in any file, load the ux-copy skill. This includes command output, notices and questions in JavaScript, QML, Python and shell.
- Report package or workflow failures through `kendex report`. Use temporary consumer-side workarounds without editing Kendex-owned files.

## Read when

- Before starting work in a lane, every worker reads [lanes.md](docs/lanes.md) in full.
- Before structural work, writing a plugin, a host or a capability provider, or adding a kind, a capability or a manifest key: [overview.md](docs/architecture/overview.md).
- Before touching the configuration files or their judge: [configuration.md](docs/architecture/configuration.md).
- Before touching a token, the theme judge, `Theme`, a component of `qs.Ui`, a plugin-owned look, a pointer, keyboard or focus path, a Settings field, text a user reads, or any value a surface draws with: [design-system.md](docs/architecture/design-system.md).
- Before work on shell lifecycle, IPC, measurements, logs, watchers, pollers, caches, subprocesses or lane scratch: [runtime.md](docs/architecture/runtime.md).
- Before touching the Hyprland layer, a dispatch, `Compositor`, `Dispatch.js` or a shortcut: [hyprland.md](docs/architecture/hyprland.md).
- Before touching the `tui` capability, a floating TUI, a package step, a system step, or any place text could become a command: [commands-are-data.md](docs/architecture/commands-are-data.md).
- Before touching a password field, a stored token or any text that could carry a secret: [secrets.md](docs/architecture/secrets.md).
- Before touching a theme package, its judge, a theme target, apply, follow or reload, the theme catalog, a wallpaper download, the wallpaper state or the background, `ThemeRunner` or a theme view: [themes.md](docs/architecture/themes.md).
- Before touching the licence, `VERSION`, a package recipe, the installer, `vgshell self` or an update: [distribution.md](docs/architecture/distribution.md).
- Before touching an idle stage, an inhibitor, an energy setting, a wake source or a power key: [power.md](docs/architecture/power.md).
- Before touching the Jarvis daemon, its wire, a brain or a tool executor: [jarvis.md](docs/architecture/jarvis.md); before any path by which content or a credential leaves it: [jarvis-outbound.md](docs/architecture/jarvis-outbound.md).
- Before touching `scripts/validate`, a row, its inputs or its verdict, a test's environment, the nested sandbox and its harness, a fault the smoke excuses, a latency or resident-size budget, or a Jarvis test: [validation.md](docs/architecture/validation.md).
- Before writing a plugin, running validation, regenerating the README's plugin table or images, or changing a licence: [DEVELOPMENT.md](DEVELOPMENT.md).
- Before working under `shell/`, `shell/plugins/`, `shell/Ui/`, `shell/Commons/` or `scripts/`, read that directory's instructions: [shell](shell/AGENTS.md), [plugins](shell/plugins/AGENTS.md), [Ui](shell/Ui/AGENTS.md), [Commons](shell/Commons/AGENTS.md) or [scripts](scripts/AGENTS.md).

## Code Review Rules

<!-- generated by bot-instructions from kendex.toml, .kendex-generated.json, SKILL.md, schemas/renders.md, AGENTS.md. Edit [bot-instructions] in the effective manifest or the spec copy, then re-render. -->

If you are a review agent reviewing code, read .github/instructions/code-review.md before you comment.
