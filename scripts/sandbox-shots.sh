#!/usr/bin/env bash
# Capture the shell's surfaces in the nested Hyprland sandbox with grim.
#
# Usage: scripts/sandbox-shots.sh [--out DIR] [--rev REV] [--modes LIST]
#                                 [--size WxH] [--scale N]
#                                 [--theme-card NAME]
#                                 [--preview-themes LIST] [--preview-wallpaper NAME=PATH]...
#                                 [--dotfiles DIR] [--pages LIST] [--enable LIST] [--disable LIST]
#                                 [--info LIST] [--click PANE]
#                                 [--timeout SECONDS] [--keep] [SCENE...]
#                                 [--baseline-side before|after --baseline-ledger FILE]
#                                 [--title-inventory]
#       scripts/sandbox-shots.sh --check-desktop-pair BEFORE_DIR AFTER_DIR
#
# The sandbox is the smoke's own (scripts/smoke/harness.sh): its own HOME,
# runtime dir, buses and nested compositor, with the shell started inside
# it, which draws to the harness's own sink (scripts/smoke/sink/sink.c).
# grim is pointed at the nested compositor's socket alone
# (scripts/smoke/shot.sh refuses the caller's runtime dir), so nothing is
# captured or started on the live desktop. It needs the smoke's
# prerequisites, XDG_RUNTIME_DIR included, plus grim.
# restart-owed, taken only when named, captures the real core restart
# notice after a source-byte change in the private tree. font-rewrite,
# taken only when named, writes JetBrains Mono's bytes over the private
# tree's InterVariable.ttf as pacman does, unlinked then written, and
# captures the restart notice that raises, then a panel window first drawn
# after it whose display-role Label reads "Readable after the update".
# Request one scene and one mode per invocation of either, so each theme
# has a fresh shell lifetime.
# warden-states, taken only when named, is the Agent Warden panel opened
# from its shield over each state of vsys's status fixtures, then one
# notification card per level; the fixtures are this checkout's, so a
# --rev tree reads the same statuses. --warden-shots LIST, a comma list of
# its shot names such as warning-plus-info,notice-info, takes only those.
#

# SCENE is gallery, gallery-callouts, settings, wide-settings, focus, focus-open, flyout-titles, plugin-pages, manager, launcher,
# notifications, bar, panels, devtools, system, network, tailscale, tailscale-starting, tailscale-locked, tailscale-flyout, vpn, vpn-locked, remote-desktop, bluetooth, power, dialog, by-hand, reset, lock, polkit,
# greeter, narrow, theme-browser, wallpaper-browser, automations, automation-failure, googledrive, tooltips, screensaver-lock, capture, capture-notifications,
# info-dialog, keyhints, clipboard, voice, voice-setup, voice-elsewhere, dictation-setup, package-review-terminal, packages, jarvis-console, jarvis-reach, jarvis-history, jarvis-setup, elevenlabs-voices, jarvis-fleet, jarvis-role, jarvis-home, outdated, jarvis-causes, plugin-messages, page-links, tooltip-link, traffic, ai-usage, ai-usage-states, ai-usage-hide, sysmon, tui-edges, appearance, sounds, setup-tab, updates, clone-voice, displays-primary, displays-override, agent-debug, add-widget or theme-previews. settings takes the
# automations', the Jarvis, the AI Usage and the Tray pages among the plugin pages,
# each when the tree ships its plugin. plugin-pages, taken only when named, opens every
# plugin the Settings window lists, in that window's order, or with --pages
# the comma-separated ids it names. `ID:settings`, `ID:setup` and
# `ID:details` select a tab. A missing Setup tab is captured on Settings,
# with its tab strip in view. pages.tsv records the requested and shown
# tabs beside each shot. Printers also captures missing printing software,
# printing off, and cups.service masked, with each state read before capture.
# It captures
# every screen of an overflowing page. bar is the bar with every
# first-party widget and each widget's tooltip or
# hover; tooltips, taken only when named, enables and places every
# first-party plugin with a bar widget and shoots each widget's tooltip;
# panels is the Agent Warden panel, the Updates window and the
# themes panel over planted status or packages, the themes panel's
# apply held and answered by a stand-in
# runner that changes no theme; devtools is the Dev Tools window;
# appearance is the System window's Appearance group, Motion, Windows, UI
# and, where the tree ships it, Fonts, each Set by theme, then Windows with
# a corner radius of 12; sounds,
# taken only when named, is its Sounds section over the events of
# Notifications, Voice and Jarvis, then with a picker's list open and with
# one event turned off; system
# is the System window as it opens with no System section enabled, then
# System → Displays over the device fakes and two monitors when the tree
# ships it, and
# its Sound section over the sandbox's private PipeWire, then the window
# as Sound is turned off while shown, the Mouse pane and Keyboard's pane,
# widget menu and panel source menu; bluetooth is
# its Bluetooth section, then the Bluetooth dropdown, over the device
# fakes, each also with the pointer on a list row the selection is not on,
# then the widget's menu with the pointer on an entry; vpn is the VPN bar
# icon connected, warning and connecting, its flyout, with Home tunnel's
# leak check where the tree ships it, clean, leaking and over a resolv.conf
# systemd-resolved does not manage, and its System
# Settings section with a profile expanded, the remove confirmation, a
# connect that found no OpenVPN plugin and no profile, and the password
# prompt in the flyout with its field empty, with masked typed text and
# with its retry line, and in the section, over the nmcli
# stand-in and the fixtures of scripts/fixtures/vpn/;
# vpn-nord, taken only when named, is the NordVPN country list, region list
# and a city ready to change, over the recorded public catalog and Lab
# tunnel's saved single-peer profile, with no profile write or network call;
# remote-desktop, taken only
# when named, is the Remote desktop indicator idle, connected and hovered,
# its System Settings section and its Settings page with hosting on and
# off, over the remote-desktop row's stand-ins; vpn-locked, taken only when named, is the
# VPN dropdown while Tailscale's access step is offered: at rest, its
# header switch under the pointer and under keyboard focus, the switch's
# unlock mark under keyboard focus, and Sign in under the pointer over a
# signed-out tailnet; tailscale-flyout, taken only when named, is the
# Tailscale flyout and bar icon in each state the design's sheets draw,
# over the design's stand-in tailnet, then its device rows open, at their
# top and their end, with the copy and Connect in terminal icons, a row's
# Shift+F10 menu and each icon's tooltip, Copied among them, each shot's live reading recorded in
# tailscale-states.tsv; power is its flyout over the sandbox's fake
# battery and power profile daemon, its Settings page's tabs, its System
# Settings section over two idle stage owner fixtures, the section and the
# page's tabs with no profiles service, then the flyout over the daemon
# with no battery. The flyout also captures a supported charge limit off
# and on, a refused change and an unsupported battery. Older trees draw
# the same battery block in those frames, including its original gap;
# keyhints is the
# Key Hints window over the Launcher's, Settings' and Themes' shortcuts and
# its own; ai-usage is AI Usage's dropdown opened from its bar widget over
# two signed-in Claude Code accounts and two Codex accounts, at rest and
# scrolled so the dividers under its header and over its footer show, read
# as scripts/smoke/rows/ai-usage.sh reads them: the endpoint stand-in
# scripts/fixtures/ai-usage/endpoint.js on 127.0.0.1, the Codex stand-in
# beside it and planted sign-ins, with no host claude or codex on the
# shell's PATH, plus a published Copilot reading first and an AI Gateway
# reading last, with AI Gateway credits on; ai-usage-states, taken only when named, is that dropdown
# with a Claude Code account at its full weekly limit and one with no
# figures at its top; ai-usage-hide, taken only when named, is that
# dropdown over a Claude Code account whose sign-in file the helper cannot
# read, beside the Codex account, with the others hidden, then with its
# reset calendar open, and where the tree draws a card's More actions,
# with Tab's focus on the first card's, its menu opened by Enter, and the
# dropdown after Enter on Hide; jarvis-keys captures Jarvis's Keys section and, on a
# tree that has it, the former Talk mode field. jarvis-states captures the
# real widget and overlay at ready, listening, listening to an input with no
# pause, idle, thinking, speaking,
# confirmation, fault and not-set-up, plus the console's matching asks
# count. It uses the existing scripted daemon ports and package-command
# fixture. A disposable Service substitutes ready/unmuted and ready/muted microphone
# facts where the tree consumes the system mute; no audio device opens.
# Where the tree offers Hide/Show, the same scene uses both real menus
# and the production host's frame observation, never a fixture badge grant.
# It captures hidden listening, idle, speaking, held request and fault.
# jarvis-restart, over the same fixtures with the real chained engine,
# captures an open conversation whose reply stream breaks off twice: the
# bubble and the tooltip after each failure and, where the tree restarts
# Jarvis, its notification card and the console's Problems list the card's
# action opens.
# These scenes run only when named. jarvis-console is the Jarvis console
# window over the scripted daemon fixture in each conversation state and
# the package-owned Needs you/History pages, taken only when named;
# gallery-callouts, taken only when named, is the Gallery's Feedback
# section from its top, five pages, which hold its Callout examples;
# jarvis-reach is its Chat tab while the main Jarvis reading, published
# through the service's own status provider, says requests cannot be
# forwarded until a Home folder is chosen, taken only when named; jarvis-history draws plain
# problem sentences from three fixture records at default and narrow sizes
# and checks that an empty source fails its entry check; clipboard is the clipboard history over copies made on the
# nested instance's own clipboard, taken only when named; capture is
# Capture's widget, options window in each mode and Settings page at the
# Recording section, taken only when named; voice is Voice's
# on-screen display while dictating, its plasma orb fed by stand-ins for
# voxtype's status stream and audio bridge, so no audio device opens, taken
# only when named; voice-setup is the requirement notice Voice's
# Requirements install (Set up on an older tree) raises without voxtype
# and Voice's Settings page then, the screen after a
# Set up run over a voxtype stand-in ended with code 0, with Voice's
# core toast or its notification card where the tree sends one, and
# Voice's Settings page once the
# stand-ins report it ready, taken only when named;
# voice-elsewhere is Voice's Settings page beside a voxtype daemon the
# shell did not start, then once that daemon has ended, after the page's
# Stop the other voxtype run ended with code 0 where the tree offers it,
# taken only when named;
# dictation-setup captures the floating setup terminal at its model
# confirmation, over the voxtype stand-in and a real kitty terminal.
# With --rev on a tree before the core setup, it captures Voice's Set up.
# No model download, system step or authentication runs.
# package-review-terminal captures the real terminal review editor in kitty,
# with a read-only owner fixture and the real gum target rendered to scratch.
# No install, update, review agent or theme apply runs.
# agent-debug, taken only when named, is each moment of Agent Debug the
# approved VGS-2260 sheets draw: its Settings, Setup and Details tabs, a
# failed setup task's toast and a crash toast, the Inbox, and its Diagnose
# and Unmute terminals, over a stand-in journal, a stand-in agent and no
# crash, journal read or install.
# local-sync, taken only when named, is Agent Debug's window on its
# recovery choice with no diagnosis waiting, then, where the tree ships
# Local Sync, Local Sync's flyout from its bar item over two fixture jobs
# in harness.sh's stand-in user manager (local_sync_stand_ins), one
# watching and one whose copy failed, its job menu and the failed job's
# Details, and the Diagnose draft its Send to agent opens in Agent Debug's
# window with an agent chosen and with none. No job runs and no host
# journal or user manager is read.
# packages captures General > Packages in System Settings at its update
# options, then at Agent review and the optional review command.
# voice-keys is the Keys
# section of Voice's Settings page with Voice on, then the pointer on its
# first key's info icon where the tree draws one, which opens no tooltip,
# taken only when named; jarvis-setup is the Jarvis page's row
# actions with its daemon ready, as the settings scene readies it: the
# Settings tab's Setup section, then the Details tab at its Browser driver
# line and at its AI model section, then the Settings tab at its AI model
# fields with two backup models planted where the tree ships them, each
# anchor 12 px under the page's top; then, over a ready local voice, the
# Setup section with voxtype missing, with the voxtype stand-in and after
# a microphone check. The Local voice field is captured closed and open
# over the tree's setup-local choices. Private windows shows its default
# preset where the tree ships it. The scene runs only when named.
# elevenlabs-voices
# is the Jarvis page with a stored ElevenLabs key whose voices a loopback
# stand-in first refuses, then lists: the Settings tab's Voice section and
# the Details tab's ElevenLabs voices line in each state, and the Voice
# field's list open on the listed voices, taken only when named; setup-tab is
# the plugin list's required-step badge, an optional-tool icon's tooltip
# where the captured revision declares that icon, a page with no
# Setup tab, and the status fixture's Setup tab with its required Token
# step incomplete, also with the pointer on its Set up token link, and
# complete. setup-states.tsv records each fixture
# state and the tab's warning reading. It is taken only when named;
# updates is the Updates
# page with every tool it requires found or stood in and no Setup tab: its
# Settings tab, then Details, taken only when named; updates-flyout,
# taken only when named, is the Updates window over status fixtures as
# updates-flyout-MODE-checking, -available, -current and -failed, then
# before an Update that adds the system step: updates-MODE-available with
# the VGS row's aurUpgrade note and one AUR package beside the system's
# updates, updates-MODE-banner under a failed run's last-run banner, and
# updates-MODE-plan, the terminal's plan at its start question, run over
# a stand-in vgshell so no check, elevation or package step runs;
# clone-voice is the
# Jarvis page's Settings tab at the section of its Local voice model and
# the Cloned voice row on the tab the tree draws it on, Details or Setup,
# over a ready Large local voice, with the Cloned voice
# off and not set up, with the clone setup's floating terminal at its first
# consent question beside the Settings window, set up with the setting on, after Remove recording,
# and its Setup row with Large chosen and not set up (large-not-ready),
# or once in a tree without the Cloned voice, taken only when named;
# outdated is the
# Jarvis page over a stand-in
# agent-browser and a stand-in Pi that each answer a version below the
# floor Jarvis holds them to, Pi chosen as the AI model: the Details tab
# at its Browser driver line, the driver's line of its Requirements
# section, the Setup section, each on the tab the tree draws it on, and the
# core's requirement notice that Install all missing raises, its missing
# and outdated packages, over a stand-in bin/vgshell-pkg
# that answers pacman, paru and mise whatever the host runs, and that
# notice once a run of its step that changed nothing has ended, taken only
# when named; jarvis-fleet is the Settings tab's Setup section with an
# empty Jarvis home folder chosen, its session row and the console's main
# Jarvis line for it, taken only when named; jarvis-role captures Setup and
# Home as main and satellite, plus Provider and key help. A tree that
# offers Stop on Setup also shows its confirmation over the stand-in
# session. The scenes use only the selected revision's product and the
# sandbox homes. jarvis-home is the Jarvis
# page's instructions and session rows over a home whose AGENTS.md holds a
# Personality section, the row each package drift reading draws on (the
# Jarvis package row, or the Home folder step in an older tree), Setup as
# Jarvis main and as a satellite with an update and a text over its budget
# (setup-main, setup-satellite), Details' Replies rows read from the home
# and as a satellite's where the tree has them (replies-main,
# replies-satellite) and the console's main Jarvis line, taken only when named; jarvis-causes plants each Jarvis start cause and
# captures its bar widget tooltip and Setup section, taken only when named;
# automations captures its real list, editor, history and notifications;
# where the tree has a network requirement, it also captures the switch,
# scheduled and manual waits with Cancel, and an unavailable NetworkManager
# explanation. Connectivity changes only on the private device mock. The
# unavailable runner uses the sandbox's session bus, which has no
# NetworkManager name. No live-session network or systemd manager is used.
# automation-failure, taken only when named, is a failed automation run's
# notification as the tree's engine sends it, read off the stand-in
# notify-send and sent to the sandbox's notification server as it was
# written: its toast under the pointer, so its actions show, its Inbox row
# selected, and that row with the arrow key on its first action. The tree's
# notice logic supplies three more toasts from fixed run records.
# notification-limits, taken only when named, is the long notices of
# twenty-one senders, as each sender's own code words and hints them, on
# screen in batches of seven, with the pointer on a short and on a wide
# button, three toasts of one, two and three text lines, then all in the
# inbox from its top to its end and, where the tree can open a cut card,
# the theme check card open, each shot's box in items.tsv: the cards on
# screen, or the inbox panel.
# notification-actions, taken only when named, is one toast with five
# actions over a two-line message, with the pointer on it.
# jarvis-speech-only, taken only when named, is the Jarvis console's Chat
# under a voice that takes speech only, with the pointer on the locked
# message box and its reason shown, then at rest.
# add-widget, taken only when named, is the bar's widget chooser, Manage
# widgets, or Add widget in a --rev tree from before it, at rest with the
# Tick fixture on the bar, AI Usage off it and Displays turned off, with
# its rows' readings in add-widget-<mode>-rows.json; with the keyboard
# moved to its first row; after a mouse click on AI Usage's control, its
# Switch, or Add in an older tree; after a mouse click on Displays'
# control, its Enable plugin link, which turns it on and puts its widget
# on the bar, the row then showing its Switch on, or Settings in an older
# tree, which opens the Plugins window; the chooser dragged taller than it
# opened; that taller list after End, scrolled to its last row; and the
# empty bar's right-click menu, the saved configuration restored after the
# shots;
# workspaces, taken only when named, is the bar on each of two monitors,
# the first holding workspace 1 and SMOKE-WS-SHOT holding 2 and 3, each
# with a window: where the tree ships vgs.workspaces with Split by display
# on, then its Settings page; in a --rev tree from before it, where the Bar
# draws its left-workspaces built-in, both bars and the Bar's Settings page
# with its Workspaces field; the harness's workspaces, monitor and saved
# configuration restored after the shots;
# googledrive is Google Drive's bar widget, its tooltip, its popover with its
# notes folded and unfolded and every
# screen of its page's Settings, Setup and Details tabs in each state the plugin's runner reaches,
# and, with keys stored, the Setup tab with the pointer on its guide link
# and on its Replace link, and with Tab's focus on each
# over a local rclone remote and a keyring stand-in, from first run to a
# damaged folder pair list and a home in the layout of the plugin's name
# before the rename, which the plugin moves at its start, each shot once the
# plugin's own
# GoogleDriveLogic.js reads the published values as that state, taken only
# when named;
# printers is its Printers section over the CUPS stand-ins: no printer, one
# printer, two printers with the default, a busy printer and a stopped
# one, then the add flow with the devices CUPS finds and a refused
# address, and printing not installed, taken only when named;
# info-dialog opens each manifest field or status info dialog named by
# --info ID:KEY[,ID:KEY...]. --click PANE follows its page link in light
# mode and checks the System pane. The Updates Reboot notice field gets
# a CachyOS hook in the fake system tree so its choices are shown.
# reboot-notice, taken only when named, opens the unanswered Reboot notices
# panel over the Updates Settings page with the hook needed.
# plugin-messages is a plugin's message to the
# user as the tree draws it, a core toast where the tree ships
# shell/Core/Toasts.qml and else its card in vgs.notifications with
# Silence off: the clipboard's paste failure, a transient message, its
# unsaved history, a lasting one, a lasting one whose message holds a page
# reference, with the pointer on its card and, where its card draws the
# reference as a link, Settings on
# that page after a click on the card, and the lock's warning that the computer slept unlocked, sent
# through the lock's own unlock path, taken only when named; page-links is
# the acme.surfaces panel with a FormRow message holding a page reference
# to the probe fixture, then, where the tree's FormRow forwards the
# reference, the Settings window a click on its words opens on that page
# through shell.surfaces.openPage, taken only when named; tooltip-link is
# a bar item whose tooltip names another plugin's page, with the pointer on
# the link's words and then with the keyboard's focus ring on them, where
# the tree ships the acme.tiplink fixture, and else the same tooltip under
# the pointer on its item, taken only when named; focus is
# the keyboard focus proof set; dialog is the core's requirement notice;
# lock is the vgs.lock screen, locked and after wrong attempts; polkit is
# the vgs.polkit prompt, asking and after a failed attempt; greeter is the
# login screen, the core's greeter host over vgs.greeter's view; narrow holds a
# monitor 480 by 720 logical pixels and takes the bar, panels, devtools,
# dialog, lock, launcher, notifications and the first gallery pages again, each
# shot named <scene>-<mode>-narrow-*; theme-browser and wallpaper-browser
# are the vgs.themes browsers, taken only when named: the theme view
# loaded, with the pointer on a card, its rail's edges frame by frame as
# it steps one card each way (theme_edge_frames), with a filter no card
# matches, with the pointer on its Clear filter, with a refused card's
# failure line, on the chosen catalog card, on it installed and with its
# wallpaper offer; the wallpaper view on its Theme source, with the
# pointer on a card, on its This monitor scope word and on its Show all
# source line, with a typed filter, on its download card, on All and with
# a missing image's failure line.
# Each leaves vgs and the mode's theme applied. The default is every
# other scene the tree ships, or gallery and the manager's scene with
# --rev; the manager's scene is `settings` for a tree that ships
# vgs.settings and `manager`, the bar's manager panel, for one that ships
# the bar's manager built-in. A scene the tree does not ship is refused as
# `sandbox-shots: refused: scene=<scene> tree=<rev or checkout>`. --modes is a comma list of dark,
# light and rounded, dark by default with --rev and dark and light
# otherwise: dark is the defaults (theme `vgs`), light is the tree's
# catalog package themes/catalog/flexoki-light, and rounded is the
# defaults with `radius.sm`, `radius.md` and `radius.lg` at 6, 12 and 16,
# so every theme-rounded component shows whether its content clears its
# corners. catalog-NAME is the tree's catalog package
# themes/catalog/NAME, so a shot shows a component under any catalog theme;
# a NAME the catalog lacks is refused as `sandbox-shots: refused: mode=`.
# --enable LIST is a comma list of plugin ids. In each mode, before its
# first scene, the run turns each one on and waits for published enablement.
# Services, bars and backgrounds also wait for their live build. Windows
# and panes build when their scene opens them. An id
# of another shape is refused as `sandbox-shots: refused: enable=<value>`,
# and one the tree does not ship as
# `sandbox-shots: refused: enable=<id> tree=<rev or checkout>`.
# --disable LIST requests off states after scene fixtures are ready, before
# each mode's scenes. The active bar stays on so the capture retains its
# active surface; plugin-states.tsv records requested and actual states
# and that reason. Other requested plugins turn off, Themes included.
# The two lists must not share an id. plugin-states.tsv also records every
# shipped plugin's actual enablement and tool readings before each scene.
# page-states.tsv records each plugin-page image's actual theme, enablement,
# settings, choices, status and tools. It records live state; it does not
# freeze a service's poller. Pair readers compare these records before
# claiming equal states across themes or revisions.
# jarvis-task-ending draws the shutdown notification. jarvis-shell-tools
# draws the public-runtime failure hint on Details. Both call the selected
# revision's service handlers with synthetic results and are named-only.
# jarvis-voice-account and jarvis-voice-setup use the scripted speech port's
# failure gates and the selected revision's restart judge, then draw the
# stopped voice's error and Settings link. Both are named-only.
# --rev REV runs that revision's shell, bin, config and themes (git archive),
# under this checkout's harness and probe, for a before shot; the plugin
# fixtures a scene installs are that revision's, which its judge accepts.
# A scene reaches what that tree ships: the gear's and the launcher
# entries' item types, a search cleared by keys where no Clear
# search exists, and Install where a Dev Tools row has no Details.
# --scale is 1, the default, or 2: at 2 the harness holds the nested
# output at double its mode and scale 2 before the shell starts
# (shell_output_scale in scripts/smoke/harness.sh), so the layout keeps its
# logical size and the shell draws each PNG in device pixels. Another
# value is refused as `sandbox-shots: refused: scale=<value>`.
# --size WxH holds the nested output at W by H logical pixels, at the run's
# scale, for every scene, in place of the sink's 1920x1080; another shape
# is refused as `sandbox-shots: refused: size=<value>`.
# --theme-card NAME is the catalog theme the theme-browser scene selects,
# frankenstein by default. A name other than lowercase letters, digits and
# hyphens is refused as `sandbox-shots: refused: theme-card=<value>`, and
# with the theme-browser scene a name the tree's catalog lacks as
# `sandbox-shots: refused: theme-card=<value> tree=<rev or checkout>`.
# tui-edges, taken only when named and without sysmon or flyout-titles,
# whose btop stand-in it refuses, opens System Monitor's See all in the
# host's Ghostty running the host's btop, after `theme apply vgs` with
# btop's theme target alone and then with Ghostty's beside it, shot as
# tui-edges-<mode>-btop-alone and tui-edges-<mode>-btop-and-ghostty; it
# fails unless the first shows a band other than btop's background on all
# four sides of the window and the second none, with a Free meter in vgs's
# terminal.color2. It then applies the catalog's flexoki-light and shoots
# tui-edges-<mode>-btop-flexoki-light, which fails unless btop draws that
# package's palette.background, a Used meter in its terminal.color1, and
# each program name, MemB figure, per-core percentage and temperature in a
# colour that reads at 4.5:1 or more on it. A
# sheet of a themed TUI at its class size takes these shots. A host without
# xdg-terminal-exec, ghostty or btop leaves it not measured.
# theme-previews, taken only when named, applies each theme of
# --preview-themes, a comma list of package names, and shoots
# theme-preview-<name>: the theme's desktop with the standard bar widgets,
# the System window on Displays and Ghostty running tmux and Neovim from
# --dotfiles, a stow tree holding tmux/ and nvim/, with the Neovim plugins
# and tmux plugin of this user's home copied in. A catalog package's
# wallpaper is the file its --preview-wallpaper NAME=PATH names
# (scripts/theme-previews.sh passes them). A scene argument that is missing
# or names nothing is refused as `sandbox-shots: refused: <option>=<value>`.
# The screensaver-lock scene runs the screensaver from its idle watch and
# lets the lock's idle watch lock the session under it: screensaver-lock-
# <mode>-running before the lock, -locked once the compositor confirms the
# lock, and -revealed after one pointer move. No shot before the move parks
# the pointer, since a move is the input that ends a cover. On a tree whose
# lock ends the screensaver, -locked already shows the lock screen. It
# releases the lock with `sessionUnlock` and puts both plugins back.
# The lock scene enables vgs.lock with its sleep hook and idle watch off,
# locks the nested session, and shoots the lock screen, then after one and
# after ten wrong attempts. No password is typed and no PAM runs: the
# probe calls the service's `fail()`, the step PAM's refusal takes, and
# releases the lock with `sessionUnlock`, test code that never ships
# (docs/decisions/D062-native-lock-and-polkit-plugins.md). It disables the probe
# fixture, which holds `lock`, while it runs, when the settings scene
# enabled it.
# The greeter scene starts a second qs on shell/greeter.qml, as
# rows/greeter.sh does, over the smoke's fixture session directories, the
# mode's theme file and a stand-in getent that lists one fixture account,
# so no host account shows; no greetd socket exists, so nothing reaches
# PAM. It shoots once the view has chosen its session, then stops the host.
# The polkit scene builds the plugin's own Prompt.qml over a stand-in
# authentication flow the probe owns, in a stand-in of the summon host's
# overlay surface (polkitStandInOpen in scripts/smoke/Probe.qml), with
# vgs.polkit disabled, so no agent and no request exist. Nothing is typed,
# the stand-in's submit only counts, and the scene reads that no request
# went live and no authentication helper ran. The Settings scene enables
# vgs.automations over the harness's automations_stand_ins for its page's
# shot, so no call reaches the host's systemd user manager, and leaves its
# enablement as it found it: a tree with the setup steps of D061 enables
# the plugin for their Automations shot, which comes later in the same
# mode. It enables vgs.jarvis for its page's shot, once the daemon
# answers, over the J09 world the harness prepares for every sandbox
# (scripts/smoke/harness.sh), so the child reaches no audio, account,
# network or desktop, and disables it again.
#
# PNGs go to DIR, which must lie under this checkout's tmp/; the default is
# tmp/sandbox-shots/<UTC time>[-REV][-x2]. shots.tsv beside them lists each shot
# with the sha256 of its file, how it was proved current, and whether the
# shot had chrome such as a tooltip or focus ring (shot.sh). desktop.tsv records
# each scene's sampled desktop
# before its surfaces open: scene, mode, source commit, x, y and RGB hex.
# --check-desktop-pair compares those records and exits 1 if a sample
# differs or a record is missing or unreadable. It starts no sandbox.
# items.tsv lists the box of the surface's items a scene read over IPC for a shot,
# as name, x, y, width and height in device pixels, which
# scripts/readme-shots.sh's item crop cuts: the theme browser's tabs,
# selected card and name in its installed shot. Each shot is of the
# nested compositor's first output alone, which the harness sized (grim
# -o), so an output a scene adds never enters a capture.
#
# A scene with a missing tool names itself not measured and leaves the
# other scenes running. Exit 0 when every shot was taken. Exit 77 when a
# prerequisite is missing. Exit 1 when any step or shot failed.
# The baseline pair uses this same script on both sides; --rev changes only
# the product tree. See docs/architecture/validation.md#screenshot-baselines.
set -euo pipefail

desktop_pair_check() { # BEFORE_DIR AFTER_DIR
  python3 - "$@" <<'PYDESKTOP'
import csv, pathlib, re, sys
def read(directory):
    rows = {}
    with (pathlib.Path(directory) / "desktop.tsv").open() as source:
        for scene, mode, commit, x, y, rgb in csv.reader(source, delimiter="\t"):
            key = (scene, mode)
            if key in rows or not re.fullmatch(r"[0-9a-f]{6}", rgb):
                raise ValueError("invalid desktop record")
            if not scene or not mode or not commit or int(x) < 0 or int(y) < 0:
                raise ValueError("invalid desktop record")
            rows[key] = (x, y, rgb)
    if not rows:
        raise ValueError("empty desktop record")
    return rows
try:
    before, after = map(read, sys.argv[1:])
    if before.keys() != after.keys():
        raise ValueError("desktop scene sets differ")
    for scene, mode in before:
        a, b = before[(scene, mode)], after[(scene, mode)]
        if a != b:
            print("sandbox-shots: desktop-pair=differ scene=%s mode=%s before=%s after=%s" %
                  (scene, mode, ",".join(a), ",".join(b)))
            sys.exit(1)
        print("sandbox-shots: desktop-pair=same scene=%s mode=%s rgb=%s" % (scene, mode, a[2]))
except (OSError, ValueError) as error:
    print("sandbox-shots: desktop-pair=unreadable cause=%s" % error, file=sys.stderr)
    sys.exit(1)
PYDESKTOP
}

# Ledger records are JSON tuples, not lines split on a check's punctuation.
# The seal covers their exact bytes, including the valid empty record set.
shots_baseline_io() { # key|load|seal LEDGER SCRIPT WORLD [SCENE MODE LABEL GOT WANT]
  python3 - "${sandbox:-}" "${rt_dir:-}" "$@" <<'PYBASELINE'
import hashlib, json, os, stat, sys
sandbox, runtime, action, path, script, world, *fields = sys.argv[1:]
def encode(row):
    return json.dumps(row, ensure_ascii=True, separators=(",", ":"))
try:
    if action == "key":
        # harness.sh acquires sandbox and rt_dir independently inside the
        # world. Replace those roots before their enclosing world; retain
        # paths with unproved ownership, even mktemp-looking ones.
        roots = [(sandbox, "<sandbox>"), (runtime, "<runtime>"), (world, "<world>")]
        if world and runtime:
            roots.append((world + "/runtime/" + os.path.basename(runtime), "<runtime-backing>"))
        row = fields.copy()
        for root, marker in sorted(roots, key=lambda pair: len(pair[0]), reverse=True):
            if root:
                row[2:] = [marker if s == root else s.replace(root + "/", marker + "/") for s in row[2:]]
        print(encode(row))
    else:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as source:
            if not stat.S_ISREG(os.fstat(source.fileno()).st_mode):
                raise ValueError("not-regular")
            data = source.read()
            if action == "seal":
                held, named = os.fstat(3), os.fstat(source.fileno())
                if (held.st_dev, held.st_ino) != (named.st_dev, named.st_ino):
                    raise ValueError("owner-changed")
        script_hash = hashlib.sha256(open(script, "rb").read()).hexdigest()
        if action == "seal":
            seal = encode({"script": script_hash, "sha256": hashlib.sha256(data).hexdigest()}) + "\n"
            with os.fdopen(os.dup(3), "wb") as output:
                output.write(seal.encode())
        elif action == "load":
            lines = data.splitlines(keepends=True)
            if not lines:
                raise ValueError("unsealed")
            seal = json.loads(lines[-1])
            body = b"".join(lines[:-1])
            if seal != {"script": script_hash, "sha256": hashlib.sha256(body).hexdigest()}:
                raise ValueError("seal-mismatch")
            records = []
            for line in lines[:-1]:
                row = json.loads(line)
                if not isinstance(row, list) or len(row) != 5 or not all(isinstance(s, str) for s in row):
                    raise ValueError("invalid-record")
                if row[2].startswith("control:"):
                    raise ValueError("control-record")
                records.append(encode(row))
            # Publish nothing until every record has been read and verified.
            for record in records:
                print(record)
        else:
            raise ValueError("unknown-action")
except (OSError, ValueError, TypeError) as error:
    print("sandbox-shots: baseline=refused cause=%s" % error, file=sys.stderr)
    sys.exit(1)
PYBASELINE
}

shots_baseline_start() {
  [[ -n $baseline_side ]] || return 0
  local definition records key name
  declare -gA shots_baseline_keys=()
  # Keep verdict.sh as the tally owner, including failures from readers and
  # operations. The private delegate is its actual function, not a twin.
  : >"$sandbox/shots-verdict.sh"
  for name in fail expect expect_poll; do
    definition="$(declare -f "$name")" || return
    [[ $definition == "$name ()"* ]] || return 1
    printf '%s\n' "${definition/#$name /shots_normal_$name }" >>"$sandbox/shots-verdict.sh"
  done
  source "$sandbox/shots-verdict.sh"
  if [[ $baseline_side == before ]]; then
    # noclobber acquires the file before we retain its descriptor. It also
    # refuses a pre-existing symlink, without deleting another run's file.
    set -C
    exec {shots_baseline_fd}>"$baseline_ledger" || { set +C; return 1; }
    set +C
  else
    records="$(shots_baseline_io load "$baseline_ledger" "$self" "")" || return
    while IFS= read -r key; do
      [[ -z $key ]] || shots_baseline_keys["$key"]=1
    done <<<"$records"
  fi
  fail() { shots_baseline_failure "$@"; }
  expect() { shots_baseline_expect shots_normal_expect "$@"; }
  expect_poll() { shots_baseline_expect shots_normal_expect_poll "$@"; }
}

shots_baseline_expect() { # SHARED_EXPECT LABEL WANT CMD...
  local checker="$1" shots_baseline_assertions="${shots_baseline_assertions:-false}"
  shift
  # These commands produce operation acknowledgements, not observations.
  # Classify the producer, never its returned product value.
  case "$3" in
    ipc)
      case "${4:-}:${5:-}" in
        shell:hide|shell:summon|shell:movePluginWidget|shell:openTui|shell:reloadConfig|shell:rescanPlugins|shell:setPluginEnabled|shell:setPluginPlaced|\
        smoke:invokeInstance|smoke:invokeInstanceArgs|smoke:heldStatusSet|smoke:holdStatus|smoke:scrollMenu|smoke:sessionUnlock|smoke:polkitStandInDrop|smoke:polkitStandInFail|smoke:polkitStandInOpen|\
        *:invoke)
          shots_baseline_assertions=false ;;
      esac ;;
    jarvis_asks_request|jarvis_asks_refresh|jarvis_asks_page|power_display_wake_set|power_display_wake_end)
      shots_baseline_assertions=false ;;
    held_status_set)
      shots_baseline_assertions=false ;;
    hypr|notes|settings_scroll_set|cups_world|cups_signal|cups_uninstalled_copy|power_add_battery|bluez|shot_reset_ask|network_shot_other_reveal|network_shot_cancel_reveal|network_shot_reveal|tailscale_shot_end|tailscale_shot_top|tailscale_flyout_scroll_end|tailscale_section_reveal|vpn_shot_top|vpn_shot_end)
      shots_baseline_assertions=false ;;
  esac
  "$checker" "$@"
}

shots_baseline_failure() {
  local key
  # expect's and expect_poll's dynamically scoped fields are the shared
  # assertion boundary. All other fail callers retain verdict.sh's result.
  # A control's subshell is deeper than the harness's declared row scope.
  if [[ ${shots_baseline_assertions:-false} == true &&
        ( ${FUNCNAME[2]:-} == shots_normal_expect || ${FUNCNAME[2]:-} == shots_normal_expect_poll ) &&
        ${status:-1} == 0 && ${got:-} != "${want:-}" &&
        ${label:-} != control:* &&
        $row_class != operation && $row_class != hold ]] &&
      (( BASH_SUBSHELL <= ${smoke_poll_scope:-0} )) &&
      [[ ! -s $ipc_timeout_log && ${got:-} != unreadable && ${got:-} != unreadable:* ]]; then
    key="$(shots_baseline_io key "" "" "${VGSHELL_WORLD_ROOT:-}" "$scene" "$mode" "$label" "$got" "$want")" || return
    if [[ $baseline_side == before ]]; then
      printf '%s\n' "$key" >&"$shots_baseline_fd" || return
    elif [[ -z ${shots_baseline_keys["$key"]+known} ]]; then
      shots_normal_fail "$@"
      return
    fi
    printf '  SKIP  baseline-%s: %s\n' "$baseline_side" "$label"
    smoke_check_secs skip "$label"
    return 0
  fi
  shots_normal_fail "$@"
}

shots_baseline_safety() {
  local shots_baseline_assertions=false
  "$@"
}

shots_scene_run() {
  local shots_baseline_assertions=true
  "$@"
}

if [[ ${1:-} == --check-desktop-pair ]]; then
  [[ $# -eq 3 ]] || { printf 'sandbox-shots: refused: desktop-pair-arguments\n' >&2; exit 2; }
  desktop_pair_check "$2" "$3"
  exit
fi

argv=("$@")
timeout_s=60
keep=false
warden_shots=""
out=""
rev=""
modes=""
scale=1
shot_size=""
theme_card="frankenstein"
preview_themes=()
declare -A preview_wallpaper=()
preview_dotfiles=""
page_ids=()
info_entries=()
click_pane=""
enable_ids=()
disable_ids=()
scenes=()
title_inventory=false
baseline_side=""
baseline_ledger=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) out="$2"; shift 2 ;;
    --rev) rev="$2"; shift 2 ;;
    --modes) modes="$2"; shift 2 ;;
    --size) shot_size="$2"; shift 2 ;;
    --scale) scale="$2"; shift 2 ;;
    --theme-card) theme_card="$2"; shift 2 ;;
    --preview-themes) IFS=, read -r -a preview_themes <<<"$2"; shift 2 ;;
    --preview-wallpaper) preview_wallpaper["${2%%=*}"]="${2#*=}"; shift 2 ;;
    --dotfiles) preview_dotfiles="$2"; shift 2 ;;
    --pages) IFS=, read -r -a page_ids <<<"$2"; shift 2 ;;
    --info) IFS=, read -r -a info_entries <<<"$2"; shift 2 ;;
    --click) click_pane="$2"; shift 2 ;;
    --enable) enable_arg="$2"; shift 2 ;;
    --disable) disable_arg="$2"; shift 2 ;;
    --timeout) timeout_s="$2"; shift 2 ;;
    --keep) keep=true; shift ;;
    --warden-shots) warden_shots="$2"; shift 2 ;;
    --title-inventory) title_inventory=true; shift ;;
    --baseline-side) baseline_side="${2:-}"; shift 2 ;;
    --baseline-ledger) baseline_ledger="${2:-}"; shift 2 ;;
    -h|--help) awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 0 ;;
    restart-owed|font-rewrite|reboot-notice) scenes+=("$1"); shift ;;
    jarvis-restart|jarvis-task-ending|jarvis-shell-tools|jarvis-voice-account|jarvis-voice-setup) scenes+=("$1"); shift ;;
    local-sync) scenes+=("$1"); shift ;;
    warden-states) scenes+=("$1"); shift ;;
    vpn-nord) scenes+=("$1"); shift ;;
    notification-limits) scenes+=("$1"); shift ;;
    notification-actions|jarvis-role|jarvis-speech-only) scenes+=("$1"); shift ;;
    notice-banners) scenes+=("$1"); shift ;;
    workspaces) scenes+=("$1"); shift ;;

    link-icons|sysmon|tui-edges|gallery|gallery-callouts|settings|info-dialog|wide-settings|focus|focus-open|flyout-titles|plugin-pages|manager|launcher|notifications|bar|panels|capture|capture-notifications|keyhints|clipboard|voice|voice-setup|voice-elsewhere|dictation-setup|package-review-terminal|packages|voice-keys|jarvis-keys|jarvis-states|jarvis-console|jarvis-reach|jarvis-history|jarvis-setup|jarvis-home-repair|elevenlabs-voices|jarvis-fleet|jarvis-home|outdated|jarvis-causes|plugin-messages|page-links|tooltip-link|traffic|ai-usage|ai-usage-states|ai-usage-hide|devtools|system|appearance|sounds|network|tailscale|tailscale-starting|tailscale-locked|tailscale-flyout|tailscale-section|vpn|vpn-locked|remote-desktop|bluetooth|printers|power|dialog|by-hand|reset|lock|polkit|greeter|narrow|theme-browser|wallpaper-browser|automations|automation-failure|googledrive|tooltips|screensaver|screensaver-lock|theme-previews|setup-tab|updates|updates-flyout|clone-voice|displays-primary|displays-override|agent-debug|add-widget) scenes+=("$1"); shift ;;
    *) printf 'sandbox-shots: refused: argument=%s\n' "$1" >&2; exit 2 ;;
  esac
done
if [[ -n $baseline_side || -n $baseline_ledger ]]; then
  [[ ( $baseline_side == before || $baseline_side == after ) && -n $baseline_ledger ]] ||
    { printf 'sandbox-shots: refused: baseline-arguments\n' >&2; exit 2; }
fi
[[ -n $modes ]] || { if [[ -n $rev ]]; then modes=dark; else modes=dark,light; fi; }
IFS=, read -r -a mode_list <<<"$modes"
for mode in "${mode_list[@]}"; do
  [[ $mode == dark || $mode == light || $mode == rounded ]] && continue
  [[ $mode =~ ^catalog-[a-z0-9][a-z0-9-]*$ ]] || { printf 'sandbox-shots: refused: mode=%s\n' "$mode" >&2; exit 2; }
done
[[ $scale == 1 || $scale == 2 ]] || { printf 'sandbox-shots: refused: scale=%s\n' "$scale" >&2; exit 2; }
[[ -z $shot_size || $shot_size =~ ^[1-9][0-9]*x[1-9][0-9]*$ ]] || { printf 'sandbox-shots: refused: size=%s\n' "$shot_size" >&2; exit 2; }
[[ $theme_card =~ ^[a-z0-9][a-z0-9-]*$ ]] || { printf 'sandbox-shots: refused: theme-card=%s\n' "$theme_card" >&2; exit 2; }
# A plugin id has the shape of PLUGIN_ID_PATTERN in shell/Core/ConfigLogic.js.
plugin_id='[a-z0-9]+(\.[a-z0-9-]+)+'
if [[ -n ${enable_arg+set} ]]; then
  [[ $enable_arg =~ ^$plugin_id(,$plugin_id)*$ ]] || { printf 'sandbox-shots: refused: enable=%s\n' "$enable_arg" >&2; exit 2; }
  IFS=, read -r -a enable_ids <<<"$enable_arg"
fi
if [[ -n ${disable_arg+set} ]]; then
  [[ $disable_arg =~ ^$plugin_id(,$plugin_id)*$ ]] || { printf 'sandbox-shots: refused: disable=%s\n' "$disable_arg" >&2; exit 2; }
  IFS=, read -r -a disable_ids <<<"$disable_arg"
fi
for id in "${enable_ids[@]}"; do
  for disabled in "${disable_ids[@]}"; do
    [[ $id != "$disabled" ]] || { printf 'sandbox-shots: refused: state=%s reason=enabled-and-disabled\n' "$id" >&2; exit 2; }
  done
done

self="$(readlink -f -- "${BASH_SOURCE[0]}")"
repo="$(cd -- "$(dirname -- "$self")/.." && pwd)"
checkout="$repo"
capture_source="${VGSHELL_SHOTS_SOURCE:-${rev:-$(git -C "$checkout" rev-parse HEAD)}}"
if [[ $title_inventory == true && -z $rev && -z ${VGSHELL_SHOTS_SOURCE:-} ]]; then
  capture_source="tree:$(git -C "$checkout" write-tree)"
fi
export VGSHELL_SHOTS_SOURCE="$capture_source"
if ! command -v grim >/dev/null 2>&1; then
  printf 'sandbox-shots: status=not-measured missing=grim\n'
  exit 77
fi
source "$checkout/scripts/smoke/shot.sh"
source "$checkout/scripts/smoke/tree.sh"
[[ -n $out ]] || out="$checkout/tmp/sandbox-shots/$(date -u +%Y%m%dT%H%M%SZ)${rev:+-$rev}$([[ $scale == 1 ]] || echo "-x$scale")"
SHOT_DIR="$(shot_dir_under "$checkout" "$out")" || exit 2
world_args=(--vpn-state --out "$SHOT_DIR" --out "$checkout/tmp/display-record" --out "$checkout/tmp/qml-smoke")
if [[ -n $baseline_side ]]; then
  baseline_parent="$(shot_dir_under "$checkout" "$(dirname -- "$baseline_ledger")")" || exit 2
  baseline_ledger="$baseline_parent/$(basename -- "$baseline_ledger")"
  world_args+=(--out "$baseline_parent")
fi
[[ $keep != true ]] || world_args+=(--keep)
"$checkout/scripts/smoke/gpu-fence.sh" --vpn-state --check || exec "$checkout/scripts/smoke/gpu-fence.sh" "${world_args[@]}" "$self" --out "$SHOT_DIR" "${argv[@]}"
if [[ -e $SHOT_DIR/shots.tsv ]]; then printf 'sandbox-shots: refused: out-dir-used=%s\n' "$SHOT_DIR" >&2; exit 2; fi

source_tree=""
if [[ -n $rev ]]; then
  git -C "$checkout" rev-parse --verify --quiet "$rev^{commit}" >/dev/null || { printf 'sandbox-shots: refused: rev=%s\n' "$rev" >&2; exit 2; }
  source_tree="$(mktemp -d "$TMPDIR/vgshell-shots-tree.XXXXXX")"
  if ! tree_export "$checkout" "$rev" "$source_tree"; then
    printf 'sandbox-shots: refused: rev-export=%s\n' "$rev" >&2
    exit 2
  fi
fi

# Which plugin manager the tree ships picks the manager's scene.
tree="${source_tree:-$checkout}"
# What the tree draws decides how a scene reaches it, so a --rev tree from
# before a control existed is still captured: the bar's gear and the
# launcher's bar entry are BarItems or older items, and the Settings list
# may have no Clear search.
tree_has() { grep -qF -- "$2" "$tree/$1" 2>/dev/null; }
gear_type=IconButton
[[ -f $tree/shell/Ui/controls/BarItem.qml ]] && gear_type=BarItem
launcher_entry_item=false
tree_has shell/plugins/vgs.launcher/Widget.qml "BarItem {" && launcher_entry_item=true
has_clear_search=false
tree_has shell/plugins/vgs.settings/ListPage.qml '"Clear search"' && has_clear_search=true
# The Plugins list's rows are NavigationRows, or ListItems in an older tree.
list_row=ListItem
tree_has shell/plugins/vgs.settings/ListPage.qml "NavigationRow {" && list_row=NavigationRow
# A Disclosure's row is a NavigationRow, or a ListItem in an older tree.
disclosure_row=ListItem
tree_has shell/Ui/layout/Disclosure.qml "NavigationRow {" && disclosure_row=NavigationRow
# The Tailscale flyout's Exit node row is a NavigationRow, or a ListItem in an older tree.
exit_row=ListItem
tree_has shell/plugins/vgs.tailscale/TailscaleBody.qml "NavigationRow {" && exit_row=NavigationRow
# The System sidebar's Shell & Plugins row is a ContentRow, or a ListItem in
# an older tree.
footer_row=ListItem
tree_has shell/plugins/vgs.system/Sidebar.qml "ContentRow {" && footer_row=ContentRow
# Google Drive's notes line is a ContentRow, or a ListItem in an older tree.
notes_row=ListItem
tree_has shell/plugins/vgs.google-drive/Panel.qml "ContentRow {" && notes_row=ContentRow
# A tree whose plugin page has two pages draws Status and Requirements on
# Details; page_details moves the open page there, and an older tree's one
# page needs no move.
has_tab_pages=false
tree_has shell/plugins/vgs.settings/PluginPage.qml "TabPages {" && has_tab_pages=true
page_details() { ! "$has_tab_pages" || settings_details; }
# The line that owns secret entry also owns its action's label.
has_add_key=false
tree_has shell/plugins/vgs.settings/StatusLine.qml 'text: "Add key"' && has_add_key=true
keys_action=Connect
! "$has_add_key" || keys_action="Add key"
# A tree whose plugin page has a Setup tab draws a plugin's setup steps,
# stored keys, setup screens and, beside them, its Requirements there; an
# older tree draws the first three on Settings. page_setup moves the open
# page to the tab that draws them.
has_setup_tab=false
tree_has shell/plugins/vgs.settings/Steps.js "function setupTab(" && has_setup_tab=true
page_setup() {
  if "$has_setup_tab"; then settings_setup; return; fi
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the plugin page shows Settings" 0 settings_tab
}
# The published status row names its placement. Optional actions can stay
# on Details even when required tools give the plugin a Setup tab.
# status_tab ID KEY prints the tab that draws it; page_status moves there.
status_tab() { # ID KEY
  status_row "$1" "$2" | py_reply 'import json,sys; r=json.load(sys.stdin); print("Settings" if r.get("setting") else "Setup" if r.get("setup") or r.get("step") else "Details")'
}
page_status() { # ID KEY
  local tab
  tab="$(status_tab "$1" "$2")" || return 1
  case $tab in
    Settings) settings_tab_click Settings || return 1
      expect_poll "the status setting page shows Settings" Settings settings_tab_text ;;
    Setup) page_setup ;;
    Details) page_details ;;
    *) printf 'sandbox-shots: refused: status-page=%s/%s value=%s\n' "$1" "$2" "$tab" >&2; return 1 ;;
  esac
}
page_keys() { page_status vgs.notifications slackTokens; }
# A tree whose plugin page holds a save bar keeps a typed value until it is
# saved and asks before a page with one is left.
has_save_bar=false
tree_has shell/plugins/vgs.settings/PluginPage.qml "SaveBar {" && has_save_bar=true
card_hover_state=false
tree_has shell/Ui/layout/AngledCard.qml "property bool hovered" && card_hover_state=true
# A tree whose rescanPlugins names the scan revision is read once the scan
# has landed (the harness's rescan); an older one answers a bare `ok`.
# Scenes run over the sandbox's copy (tree="$repo" below), whose
# shell/shell.qml is the smoke observer's entry: the product's own entry,
# which declares scanRevision, is shell/SmokeProduct.qml there
# (tree_smoke_observer in scripts/smoke/tree.sh).
tree_rescan() { # LABEL
  if tree_has shell/SmokeProduct.qml "function scanRevision("; then rescan "$1"; else expect "$1" ok ipc shell rescanPlugins; fi
}
tooltip_widgets=()
for widget in "$tree"/shell/plugins/vgs.*/Widget.qml; do
  [[ -f $widget ]] && tooltip_widgets+=("$(basename -- "$(dirname -- "$widget")")")
done
manager_scene=""
if [[ -f $tree/shell/plugins/vgs.settings/manifest.json ]]; then manager_scene=settings
elif [[ -f $tree/shell/plugins/vgs.bar/Manager.qml ]]; then manager_scene=manager
fi
# scene_ships SCENE: whether the tree ships what SCENE draws. The dialog is
# the core's notice, raised for the checkout's acme.needs fixture.
ships_plugin() { local id; for id; do [[ -f $tree/shell/plugins/$id/manifest.json ]] || return 1; done; }
scene_ships() {
  case $1 in
    notice-banners) ships_plugin vgs.settings vgs.system vgs.packages vgs.network vgs.vpn vgs.tailscale vgs.bluetooth vgs.updates vgs.windows ;;
    restart-owed) [[ -f $tree/shell/Hosts/NoticeHost.qml && -f $tree/shell/Core/Registry.qml ]] ;;
    font-rewrite) scene_ships restart-owed && [[ -f $tree/shell/assets/fonts/InterVariable.ttf && -f $tree/shell/assets/fonts/JetBrainsMono-Variable.ttf ]] ;;
    sysmon) ships_plugin vgs.sysmon vgs.settings ;;
    tui-edges) ships_plugin vgs.sysmon ;;
    settings|manager) [[ $1 == "$manager_scene" ]] ;;
    plugin-pages|info-dialog) [[ $manager_scene == settings ]] ;;
    setup-tab) [[ $manager_scene == settings && $has_setup_tab == true ]] ;;
    wide-settings) ships_plugin vgs.system vgs.displays vgs.mouse vgs.sound vgs.settings vgs.agent-warden ;;
    gallery|gallery-callouts) ships_plugin vgs.gallery ;;
    focus) ships_plugin vgs.gallery vgs.settings ;;
    focus-open) ships_plugin vgs.settings vgs.network vgs.system ;;
    flyout-titles) ships_plugin vgs.sysmon vgs.settings vgs.network vgs.sound vgs.updates ;;
    launcher) ships_plugin vgs.launcher ;;
    notifications) ships_plugin vgs.notifications vgs.themes ;;
    automations) ships_plugin vgs.automations ;;
    automation-failure) ships_plugin vgs.automations vgs.notifications ;;
    notification-limits) ships_plugin vgs.notifications ;;
    notification-actions) ships_plugin vgs.notifications ;;
    jarvis-speech-only) ships_plugin vgs.jarvis ;;
    screensaver) ships_plugin vgs.screensaver ;;
    screensaver-lock) ships_plugin vgs.screensaver vgs.lock ;;
    bar) ships_plugin vgs.bar vgs.launcher vgs.agent-warden vgs.updates vgs.themes ;;
    tooltips) scene_ships bar ;;
    panels) ships_plugin vgs.agent-warden vgs.updates vgs.themes ;;
    warden-states) ships_plugin vgs.agent-warden vgs.notifications ;;
    capture) ships_plugin vgs.capture ;;
    capture-notifications) ships_plugin vgs.capture vgs.notifications ;;
    keyhints) ships_plugin vgs.keyhints vgs.launcher vgs.settings vgs.themes ;;
    clipboard) ships_plugin vgs.clipboard ;;
    jarvis-console|jarvis-reach|jarvis-history) ships_plugin vgs.jarvis ;;
    jarvis-keys|jarvis-states) [[ $manager_scene == settings ]] && ships_plugin vgs.jarvis vgs.settings vgs.bar ;;
    jarvis-restart|jarvis-task-ending|jarvis-voice-account|jarvis-voice-setup) ships_plugin vgs.jarvis vgs.bar vgs.notifications ;;
    jarvis-shell-tools) [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis ;;
    voice) ships_plugin vgs.voice ;;
    voice-setup) ships_plugin vgs.voice vgs.settings ;;
    voice-elsewhere) ships_plugin vgs.voice vgs.settings && tree_has shell/plugins/vgs.voice/manifest.json '"dictation"' ;;
    dictation-setup) ships_plugin vgs.settings && { [[ -x $tree/bin/vgshell-dictation ]] || { [[ -n $rev ]] && ships_plugin vgs.voice; }; } ;;
    package-review-terminal) [[ -f $tree/bin/lib/pkg-review-settings.sh ]] ;;
    agent-debug) [[ $manager_scene == settings ]] && ships_plugin vgs.agent-debug vgs.notifications ;;
    local-sync) ships_plugin vgs.agent-debug ;;
    packages) ships_plugin vgs.system vgs.packages ;;
    plugin-messages) ships_plugin vgs.clipboard vgs.lock vgs.notifications ;;
    page-links) [[ $manager_scene == settings ]] && tree_has shell/Ui/feedback/LinkText.qml '(page:' ;;
    tooltip-link) scene_ships bar ;;
    voice-keys) [[ $manager_scene == settings ]] && ships_plugin vgs.voice ;;
    elevenlabs-voices) [[ $manager_scene == settings && $has_tab_pages == true ]] && tree_has shell/plugins/vgs.jarvis/backend/ElevenLabs.js 'async function voices(' && ships_plugin vgs.jarvis ;;
    jarvis-setup|jarvis-home-repair|jarvis-fleet|jarvis-home|outdated|jarvis-causes) [[ $manager_scene == settings && $has_tab_pages == true ]] && ships_plugin vgs.jarvis ;;
    clone-voice|jarvis-role) [[ $manager_scene == settings && $has_setup_tab == true ]] && ships_plugin vgs.jarvis ;;
    updates-flyout) ships_plugin vgs.updates ;;
    updates) [[ $manager_scene == settings ]] && ships_plugin vgs.updates && tree_has shell/plugins/vgs.settings/PluginPage.qml "detailScreens" ;;
    reboot-notice) [[ $manager_scene == settings ]] && ships_plugin vgs.updates ;;
    ai-usage|ai-usage-states|ai-usage-hide) ships_plugin vgs.ai-usage ;;
    traffic) ships_plugin vgs.traffic vgs.settings ;;
    add-widget) ships_plugin vgs.bar && [[ -f $tree/shell/plugins/vgs.bar/AddWidget.qml ]] ;;
    workspaces) ships_plugin vgs.workspaces || { ships_plugin vgs.bar && tree_has shell/plugins/vgs.bar/Bar.qml '"left-workspaces"'; } ;;
    devtools) ships_plugin vgs.devtools ;;
    system) ships_plugin vgs.system ;;
    displays-primary|displays-override) ships_plugin vgs.system vgs.displays ;;
    appearance) ships_plugin vgs.system vgs.motion vgs.windows vgs.ui ;;
    sounds) ships_plugin vgs.system vgs.sounds vgs.notifications vgs.voice vgs.jarvis ;;
    network) ships_plugin vgs.system vgs.network ;;
    tailscale) ships_plugin vgs.system vgs.tailscale ;;
    tailscale-starting|tailscale-locked|tailscale-section) ships_plugin vgs.tailscale ;;
    tailscale-flyout) ships_plugin vgs.tailscale && [[ -f $tree/shell/plugins/vgs.tailscale/ExitNodes.qml ]] ;;
    vpn) ships_plugin vgs.system vgs.vpn ;;
    vpn-nord) ships_plugin vgs.system vgs.vpn && [[ -f $tree/shell/plugins/vgs.vpn/NordSection.qml ]] ;;
    vpn-locked) ships_plugin vgs.vpn && ! ships_plugin vgs.tailscale ;;
    bluetooth) ships_plugin vgs.system vgs.bluetooth ;;
    printers) ships_plugin vgs.system vgs.printers ;;
    remote-desktop) ships_plugin vgs.system vgs.remote-desktop ;;
    power) ships_plugin vgs.power ;;
    theme-browser|wallpaper-browser) ships_plugin vgs.themes ;;
    theme-previews) ships_plugin vgs.themes vgs.system vgs.displays vgs.network vgs.bluetooth vgs.sound vgs.ai-usage vgs.agent-warden vgs.updates ;;
    dialog|by-hand|reset) [[ -f $tree/shell/Hosts/NoticeHost.qml ]] ;;
    lock) ships_plugin vgs.lock ;;
    polkit) ships_plugin vgs.polkit ;;
    googledrive|link-icons) [[ $manager_scene == settings ]] && ships_plugin vgs.google-drive && tree_has shell/plugins/vgs.google-drive/GoogleDriveLogic.js "function headline(" ;;
    greeter) ships_plugin vgs.greeter && [[ -f $tree/shell/greeter.qml ]] ;;
    narrow) scene_ships bar && scene_ships panels && scene_ships devtools && scene_ships dialog && scene_ships launcher && scene_ships notifications && scene_ships gallery ;;
    *) printf 'sandbox-shots: refused: scene=%s reason=unknown\n' "$1" >&2; exit 2 ;;
  esac
}
if [[ ${#scenes[@]} -eq 0 ]]; then
  if [[ -n $rev ]]; then
    scenes=(gallery)
    [[ -z $manager_scene ]] || scenes+=("$manager_scene")
  else
    for scene in gallery settings focus launcher notifications bar panels ai-usage devtools system network tailscale vpn bluetooth power dialog lock polkit greeter automations screensaver narrow; do
      if scene_ships "$scene"; then scenes+=("$scene"); fi
    done
  fi
fi
for scene in "${scenes[@]}"; do
  if [[ $scene == info-dialog && ${#info_entries[@]} -eq 0 ]]; then
    printf 'sandbox-shots: refused: info=empty\n' >&2; exit 2
  fi
  if ! scene_ships "$scene"; then
    printf 'sandbox-shots: refused: scene=%s tree=%s\n' "$scene" "${rev:-checkout}" >&2
    exit 2
  fi
  if [[ $scene == theme-previews ]]; then
    [[ ${#preview_themes[@]} -gt 0 ]] || { printf 'sandbox-shots: refused: preview-themes=\n' >&2; exit 2; }
    for name in "${preview_themes[@]}"; do
      [[ $name == vgs || -f $tree/themes/catalog/$name/theme.json ]] || { printf 'sandbox-shots: refused: preview-themes=%s\n' "$name" >&2; exit 2; }
      [[ $name == vgs || -f ${preview_wallpaper[$name]:-} ]] || { printf 'sandbox-shots: refused: preview-wallpaper=%s\n' "$name" >&2; exit 2; }
    done
    [[ -f $preview_dotfiles/tmux/.tmux.conf && -d $preview_dotfiles/nvim/.config/nvim ]] || { printf 'sandbox-shots: refused: dotfiles=%s\n' "$preview_dotfiles" >&2; exit 2; }
  fi
  if [[ $scene == theme-browser && ! -f $tree/themes/catalog/$theme_card/theme.json ]]; then
    printf 'sandbox-shots: refused: theme-card=%s tree=%s\n' "$theme_card" "${rev:-checkout}" >&2
    exit 2
  fi
done
for pair in "${info_entries[@]}"; do
  [[ $pair =~ ^$plugin_id:[a-zA-Z][a-zA-Z0-9-]*$ ]] || { printf 'sandbox-shots: refused: info=%s\n' "$pair" >&2; exit 2; }
  ships_plugin "${pair%:*}" || { printf 'sandbox-shots: refused: info=%s reason=plugin-missing\n' "$pair" >&2; exit 2; }
done
[[ -z $click_pane || $click_pane =~ ^$plugin_id$ ]] || { printf 'sandbox-shots: refused: click=%s\n' "$click_pane" >&2; exit 2; }
for mode in "${mode_list[@]}"; do
  [[ $mode != catalog-* || -f $tree/themes/catalog/${mode#catalog-}/theme.json ]] || { printf 'sandbox-shots: refused: mode=%s\n' "$mode" >&2; exit 2; }
done
for id in "${enable_ids[@]}"; do
  ships_plugin "$id" || { printf 'sandbox-shots: refused: enable=%s tree=%s\n' "$id" "${rev:-checkout}" >&2; exit 2; }
done
for id in "${disable_ids[@]}"; do
  ships_plugin "$id" || { printf 'sandbox-shots: refused: disable=%s tree=%s\n' "$id" "${rev:-checkout}" >&2; exit 2; }
done

# shellcheck disable=SC2034 # the harness sourced below reads it
shell_output_scale="$scale"
# A plugin that holds `dictation`, as Voice does, has the core start a
# voxtype daemon, so no shell of a run finds the host's voxtype or its
# bridge (harness.sh's shell_hidden_commands); a scene that dictates stands
# the smoke's stand-in in the shell's own directory.
shell_hidden_commands=(voxtype voxtype-audio-bridge)
# The setup steps' shots draw each install button, which a Settings page
# offers only while its command is absent; on a host that has vsys, mise or
# the browser-policy writer they would draw none. The shell finds those
# three absent (harness.sh's shell_hidden_commands); a scene that stands
# its own stand-in for one, as panels does for vsys and devtools for mise,
# still finds it, and the shot of that button is then skipped. focus and
# jarvis-causes run the settings setup too (need_setup), which ships the
# chromium target: a later theme apply would run its reload hook were the
# writer found.
# Wide Settings keeps Warden's summary command absent while its fields draw.
if [[ " ${scenes[*]} " == *" wide-settings "* ]] ||
   [[ " ${scenes[*]} " =~ " "(settings|focus|jarvis-causes)" " && -f $tree/shell/plugins/vgs.settings/Steps.js ]]; then
  shell_hidden_commands+=(vsys mise vgshell-browser-policy)
fi
if [[ " ${scenes[*]} " == *" by-hand "* ]]; then
  # shellcheck disable=SC2034 # the harness sourced below reads it
  shell_hidden_commands+=(pacman paru yay apt-get dnf5 dnf nix flatpak mise sudo doas run0)
fi
# AI Usage reads the sign-ins through stand-ins alone, so the shell finds no
# host claude or codex.
if [[ " ${scenes[*]} " == *" ai-usage "* || " ${scenes[*]} " == *" ai-usage-states "* || " ${scenes[*]} " == *" ai-usage-hide "* ]]; then
  shell_hidden_commands+=(claude codex)
fi
# Agent Debug offers only the agents the scene stands in, claude and codex,
# whatever agents the host runs.
if [[ " ${scenes[*]} " == *" agent-debug "* ]]; then
  shell_hidden_commands+=(claude codex copilot pi opencode)
fi
if [[ " ${scenes[*]} " == *" traffic "* ]]; then
  shell_hidden_commands+=(bandwhich)
fi
launcher_fixture=false
if [[ " ${scenes[*]} " == *" launcher "* || " ${scenes[*]} " == *" narrow "* ]]; then
  launcher_fixture=true
  harness_scene_only=true
fi
source "$checkout/scripts/smoke/harness.sh"
shots_baseline_start || exit 1
source "$checkout/scripts/smoke/jarvis-console.sh"
if [[ " ${scenes[*]} " == *" vpn "* ]] && tree_has shell/plugins/vgs.vpn/VpnLogic.js 'function dnsServerRoutes('; then
  # Use the fixture in the sandbox copy before the VPN plugin loads.
  python3 - "$repo" <<'PY' || exit 1
import json, pathlib, sys
repo = pathlib.Path(sys.argv[1])
reader = repo / "shell/plugins/vgs.vpn/LeakCheck.qml"
fixture = repo / "scripts/fixtures/vpn/resolv-tunnel.conf"
source = reader.read_text()
path = '"/etc/resolv.conf"'
assert source.count(path) == 1 and fixture.is_file()
reader.write_text(source.replace(path, json.dumps(str(fixture))))
PY
fi
if [[ $launcher_fixture == true ]]; then
  # DesktopEntries otherwise reads /usr/share/applications. Plant before
  # its first load, with no host applications in the capture's data paths.
  mkdir -p -- "$home/.local/share/applications" "$sandbox/launcher-data"
  while IFS='|' read -r id name; do
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=true\n' "$name" >"$home/.local/share/applications/$id.desktop"
  done <<'APPS'
capture-shelly|Shelly
capture-sunshine|Sunshine
capture-avahi|Avahi SSH Server Browser
APPS
  shell_start_words+=(XDG_DATA_DIRS="$sandbox/launcher-data")
  start_shell "$repo" "$sandbox/qs.log" || exit 1
fi
source "$checkout/scripts/smoke/power-fakes.sh"
if [[ " ${scenes[*]} " == *" sysmon "* || " ${scenes[*]} " == *" flyout-titles "* ]]; then
  # Presence draws See all; the scene never invokes this stand-in.
  printf '#!/usr/bin/env bash\nexit 1\n' >"$shim/btop"
  chmod 755 "$shim/btop"
  # The private copy keeps the live poller from replacing posed readings.
  cp -- "$checkout/scripts/smoke/fixtures/sysmon/Service.qml" "$repo/shell/plugins/vgs.sysmon/Service.qml"
fi
# Keep the captured revision's fixture targets outside the active target
# directory: the harness empties it, and tree is rebound after export cleanup.
# The world owns this private source for the full scene lifetime.
fixture_targets="$sandbox/fixture-targets"
cp -R -- "$tree/themes/targets" "$fixture_targets"
# Every later product read uses the sandbox's copy.
tree="$repo"
if grep -qF -- "Let VGS manage its Hyprland settings?" "$tree/shell/Core/HyprlandLayer.js" 2>/dev/null; then
  hypr_consent_connect "the screenshot sandbox answers Hyprland consent"
fi
# The plugin fixtures a scene installs: this checkout's, or with --rev that
# revision's, since its manifest judge is the one that reads them.
fixtures="$checkout/scripts/smoke/fixtures/plugins"
if [[ -n $rev ]]; then
  fixtures="$sandbox/rev-fixtures/scripts/smoke/fixtures/plugins"
  mkdir -p -- "$sandbox/rev-fixtures"
  git -C "$checkout" archive "$rev" scripts/smoke/fixtures/plugins | tar -x -C "$sandbox/rev-fixtures" || fail "the fixtures of $rev could not be exported"
fi

# The kind a first-party window has in the tree the sandbox runs: `window`
# since D044, or `panel` in a tree from before, which shipped it as a layer
# panel; and the surface it is drawn in, as surface_box names one.
summoned_kind() { # ID
  python3 -c 'import json,sys; print("window" if "window" in json.load(open(sys.argv[1]))["kinds"] else "panel")' "$tree/shell/plugins/$1/manifest.json"
}
summoned_name() { # ID
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["name"])' "$tree/shell/plugins/$1/manifest.json"
}
summoned_surface() { # KIND TITLE
  if [[ $1 == window ]]; then echo "window:$2"; else echo vgs:panel; fi
}
surface_count() { # SURFACE
  if [[ $1 == window:* ]]; then window_count "${1#window:}"; else layer_count "$1"; fi
}
gallery_kind="$(summoned_kind vgs.gallery)" || fail "the gallery's manifest is unreadable"
gallery_name="$(summoned_name vgs.gallery)" || fail "the gallery's name is unreadable"
gallery_surface="$(summoned_surface "$gallery_kind" "$gallery_name")"
# The manager's name is its window's title and its gear's label in every tree.
settings_kind=panel
settings_name=""
if [[ $manager_scene == settings ]]; then
  settings_kind="$(summoned_kind vgs.settings)" || fail "the Settings manifest is unreadable"
  settings_name="$(summoned_name vgs.settings)" || fail "the Settings name is unreadable"
fi
settings_surface="$(summoned_surface "$settings_kind" "$settings_name")"
has_agent_warden=false
has_bar_plugin=false
has_automations=false
has_jarvis=false
has_scratchpads=false
has_webapps=false
has_setup_steps=false
has_voice=false
has_ai_usage=false
has_tray=false
has_sudo=false
[[ -f $tree/shell/plugins/vgs.settings/Steps.js ]] && has_setup_steps=true
[[ -f $tree/shell/plugins/vgs.agent-warden/manifest.json ]] && has_agent_warden=true
[[ -f $tree/shell/plugins/vgs.automations/manifest.json ]] && has_automations=true
[[ -f $tree/shell/plugins/vgs.jarvis/manifest.json ]] && has_jarvis=true
[[ -f $tree/shell/plugins/vgs.scratchpads/manifest.json ]] && has_scratchpads=true
[[ -f $tree/shell/plugins/vgs.webapps/manifest.json ]] && has_webapps=true
[[ -f $tree/shell/plugins/vgs.bar/manifest.json ]] && has_bar_plugin=true
[[ -f $tree/shell/plugins/vgs.voice/manifest.json ]] && has_voice=true
[[ -f $tree/shell/plugins/vgs.ai-usage/manifest.json ]] && has_ai_usage=true
[[ -f $tree/shell/plugins/vgs.tray/manifest.json ]] && has_tray=true
[[ -f $tree/shell/plugins/vgs.sudo/manifest.json ]] && has_sudo=true
settings_count() { surface_count "$settings_surface"; }

SHOT_RUNTIME_DIR="$rt_dir"
if ! SHOT_SOCKET="$(shot_socket "$rt_dir" "$nested_socket")"; then
  fail "the nested socket is not safe to capture"
  exit 1
fi
ok "grim captures only $SHOT_SOCKET"
source "$checkout/scripts/smoke/webapps-browsers.sh"
source "$checkout/scripts/smoke/workspaces-world.sh"
# Hyprland's own notice that it was not started through start-hyprland
# would sit over the top right of every shot.
expect "the nested compositor's notices are dismissed" ok hypr dismissnotify
main_name="$(first_name)" || { fail "the monitor is unreadable"; exit 1; }
# Every shot is of this output alone, so an output a scene adds, such as a
# headless one with no size, never enters a capture.
SHOT_OUTPUT="$main_name"
ok "grim captures only the output $SHOT_OUTPUT"
# --size: the output holds WxH logical pixels at the run's scale for every
# scene. At scale 2 the harness's own hold ends first and the run's mode
# becomes the doubled size, which a scene that leaves the hold returns to.
if [[ -n $shot_size ]]; then
  size_mode="$shot_size"
  [[ $scale == 1 ]] || size_mode="$((${shot_size%x*} * 2))x$((${shot_size#*x} * 2))"
  [[ $scale == 1 ]] || release_mode "the run's scale-2 hold ends for the requested shot size" "$main_name" "$shell_output_mode" "$scale"
  hold_mode "the nested output holds the requested shot size" "$main_name" "$size_mode" "$scale"
  [[ $scale == 1 ]] || shell_output_mode="$size_mode"
fi
# The monitor's logical size, the layout coordinates the pointer helper
# takes, and the space the bar reserves at its top.
read -r mon_w mon_h bar_reserved < <(hypr -j monitors | python3 -c 'import json,sys; m=json.load(sys.stdin)[0]; print(round(m["width"] / m["scale"]), round(m["height"] / m["scale"]), m["reserved"][1])')
run_w="$mon_w" run_h="$mon_h"

unmeasured=0
shot_chrome_read() { ipc smoke shotChrome false; }
shot_chrome_clear() { ipc smoke shotChrome true; }
# clean_shot_chrome: the shot chrome cleared and polled until it reads
# `clean`, else its last word. The 5 s bound outlasts a scroll bar's
# settling, Theme.scrollArea.fadeDelay (800 ms) after the last scroll plus
# its Theme.scrollArea.fade.
clean_shot_chrome() {
  local state=unreadable
  for _ in $(seq 1 50); do
    state="$(shot_chrome_clear)" || state=unreadable
    [[ $state == clean ]] && return 0
    sleep 0.1
  done
  printf '%s\n' "$state"
  return 1
}
# take_raw NAME: one shot.
take_raw() { # NAME
  if shot "$1"; then
    if [[ $title_inventory == true ]]; then
      local inventory
      if inventory="$(ipc smoke titleInventory)"; then
        printf 'sandbox-shots: title-inventory source=%s shot=%s phase=after-frame value=%s\n' "$capture_source" "$1" "$inventory"
        printf '%s\t%s\n' "$1" "$inventory" >>"$SHOT_DIR/title-inventory.tsv"
        expect "the $1 titled panes keep their last row reachable" True py_reply 'import json,sys; rows=json.load(sys.stdin); print(isinstance(rows,list) and all(row["end"]["lastRowVisible"] and row["end"]["footerFits"] for row in rows))' <<<"$inventory"
      else
        fail "the $1 titled pane inventory is unreadable"
      fi
    fi
  else
    fail "shot $1 failed"
  fi
}
take_posed() { # NAME
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE= take_raw "$1"
}
take() { # NAME
  local chrome
  park_pointer
  if ! chrome="$(clean_shot_chrome)"; then
    fail "shot $1 not taken: chrome $chrome"
    return
  fi
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "$1"
}
# record_item NAME BOX: BOX, `[x, y, w, h]` in logical pixels of the
# first output, as shot NAME's line in items.tsv, in device pixels with
# its edges rounded outward.
record_item() {
  local line
  if line="$(python3 -c 'import json,math,sys
x, y, w, h = json.loads(sys.argv[2]); s = int(sys.argv[3])
left, top = math.floor(x * s), math.floor(y * s)
assert left >= 0 and top >= 0 and w > 0 and h > 0
print("%s\t%d\t%d\t%d\t%d" % (sys.argv[1], left, top, math.ceil((x + w) * s) - left, math.ceil((y + h) * s) - top))' "$1" "$2" "$scale" 2>/dev/null)"; then
    printf '%s\n' "$line" >>"$SHOT_DIR/items.tsv"
  else
    fail "shot $1: its item box is unreadable: $2"
  fi
}
# The crop of items fully inside their own scroll viewport, in output
# coordinates. The probe reports all input boxes in window coordinates.
shot_scroll_crop() { # SURFACE VIEW_JSON WINDOW_BOX...
  local origin
  origin="$(surface_box "$1")" || return
  shift
  python3 -c 'import json,sys
origin, view, *items = map(json.loads, sys.argv[1:])
vx,vy,vw,vh = view["box"]
left = min(x for x,y,w,h in items)
top = min(y for x,y,w,h in items)
right = max(x+w for x,y,w,h in items)
bottom = max(y+h for x,y,w,h in items)
if any(w <= 0 or h <= 0 for x,y,w,h in items) or not (left >= vx-.5 and top >= vy-.5 and right <= vx+vw+.5 and bottom <= vy+vh+.5):
    sys.exit("item boxes outside the measured viewport: " + json.dumps({"view":view["box"],"items":items}))
print(json.dumps([origin[0]+left,origin[1]+top,right-left,bottom-top]))' "$origin" "$@"
}
centre_of() { python3 -c 'import json,sys; t=sys.argv[1]; r=json.loads(t) if t.startswith("[") else None; print("%d %d" % (r[0] + r[2] / 2, r[1] + r[3] / 2) if r else "none")' "$1"; }
# hover_on LABEL HOST ID TYPE TEXT [SURFACE]: the pointer on the centre of
# that item, held until the item reports the pointer over it twice in a
# row, so a hover shot shows the hover state; an item that has no hover
# state of its own is hover_text's. Both go through point_item in
# scripts/smoke/harness.sh; a window's item needs SURFACE, the window's
# surface name, since its box is read in the window.
# window_point SURFACE HOST ID TYPE TEXT: that window item's centre on the
# output, as `X Y`.
# arriving by two motions: the launcher follows the pointer only once it
# has moved over the list (selectFromPointer in its Launcher.qml).
window_point() {
  local rect
  rect="$(ipc smoke windowGeometry "$2" "$3" "$4" "$5")" && [[ $rect == \[* ]] || return 1
  at_centre "$1" "$rect"
}
hover_on() {
  if [[ -z ${6:-} ]]; then
    if ! point_item "$2" "$3" "$4" "$5" >/dev/null; then fail "$1: $4 \"$5\" under $2 $3 never reported the pointer"; return 1; fi
  elif ! point_item "$6" "$2" "$3" "$4" "$5" >/dev/null; then
    fail "$1: $4 \"$5\" in $6 never reported the pointer"; return 1
  fi
  ok "$1"
}
# hover_text LABEL HOST ID TYPE TEXT: the pointer on the centre of a text
# that has no hover state; the caller proves the state the hover drives.
hover_text() {
  local label="$1" rect at="" x y
  for _ in $(seq 1 25); do
    rect="$(ipc smoke itemGeometry "$2" "$3" "$4" "$5")" && at="$(centre_of "$rect")" && [[ $at != none ]] && break
    at=""; sleep 0.2
  done
  if [[ -z $at ]]; then fail "$label: no $4 \"$5\" under $2 $3"; return 1; fi
  read -r x y <<<"$at"
  if ! hover "$((x - 6))" "$y" || ! hover "$x" "$y"; then fail "$label: the hover failed"; return 1; fi
  ok "$label"
}
park_pointer() {
  hover "$((mon_w - 2))" "$((mon_h - 2))" || fail "parking the pointer failed"
}
# link_hover_shot NAME TEXT: the Settings window with the pointer on the
# RowAction link TEXT of the shown page, read hovered, for a link's hover
# look beside the page's rest shot.
link_hover_shot() {
  hover_on "the pointer rests on the $2 link" "$settings_kind" vgs.settings RowAction "$2" "$settings_surface" && take_posed "$1"
  park_pointer
}
# link_focus_shot NAME TEXT: the Settings window with Tab's focus on the
# RowAction link TEXT of the shown page, up to 40 presses, each waiting up
# to 1 s for the focused item's reading to move.
link_focus_shot() {
  local want="[\"RowAction\",\"$2\"]" at before
  park_pointer
  at="$(ipc smoke activeFocusItem "$settings_kind" vgs.settings)" || at=unreadable
  for _ in $(seq 1 40); do
    [[ $at == "$want" ]] && break
    before="$at"
    type_keys -k Tab || { fail "Tab in the Settings window failed"; return 1; }
    for _ in $(seq 1 10); do
      at="$(ipc smoke activeFocusItem "$settings_kind" vgs.settings)" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
  if [[ $at != "$want" ]]; then fail "Tab never reached the $2 link: $at"; return 1; fi
  ok "Tab reaches the $2 link"
  take_posed "$1"
}
# word_hover_shot NAME TEXT: the theme browser with the pointer on its
# word TEXT, a Label in a MouseArea; on a tree that ships TextUnderline,
# once the word reads its underline shown.
word_hover_shot() {
  hover_text "the pointer rests on the $2 word" overlay vgs.themes Label "$2" || return
  if [[ -f $tree/shell/Ui/foundation/TextUnderline.qml ]]; then
    expect_poll "the $2 word draws its underline" True word_underlined
  fi
  take_posed "$1"
  park_pointer
}
word_underlined() { ipc smoke itemValues overlay vgs.themes TextUnderline visible | py_reply 'import json,sys; print(any(r.get("visible") is True for r in json.load(sys.stdin)))'; }
# narrow_begin: the nested output holds a mode 480 by 720 logical pixels at
# the run's scale, and the pointer helpers take that size, until
# narrow_end gives the run's mode back. At scale 2 the run's mode is the
# one the harness held before the shell started; at scale 1 it is the
# monitor's own mode.
narrow_main_mode=""
narrow_begin() {
  if [[ $scale == 2 ]]; then
    narrow_main_mode="$shell_output_mode"
  else
    narrow_main_mode="$(first_mode)" || fail "the monitor's mode is unreadable"
  fi
  [[ $scale == 1 ]] || release_mode "the run's scale-2 hold ends for the narrow monitor" "$main_name" "$narrow_main_mode" "$scale"
  hold_mode "the monitor is made narrower than the window" "$main_name" "$((480 * scale))x$((720 * scale))" "$scale"
  expect_poll "the monitor is 480 logical pixels wide" 480 first_width
  mon_w=480 mon_h=720
}
narrow_end() {
  release_mode "the run's mode is restored" "$main_name" "$narrow_main_mode" "$scale"
  [[ $scale == 1 ]] || hold_mode "the monitor holds its scale-2 mode again" "$main_name" "$narrow_main_mode" "$scale"
  expect_poll "the monitor has its width back" "$run_w" first_width
  mon_w="$run_w" mon_h="$run_h"
}

theme_file="$home/.config/vgshell/theme.json"
capture_mode_name() { # dark|light|rounded|catalog-NAME
  case $1 in
    catalog-*) printf '%s\n' "${1#catalog-}" ;;
    dark) echo vgs ;;
    rounded) echo rounded ;;
    light) echo flexoki-light ;;
    *) fail "the capture mode is unknown: $1"; return 1 ;;
  esac
}
set_mode() { # dark|light|rounded|catalog-NAME
  local name state
  name="$(capture_mode_name "$1")" || return 1
  # A preceding scene can change targets and queue follow of its applied
  # package. Let that owner finish before publishing this scene's mode.
  state="$(theme_idle)" && [[ $state == idle ]] || { fail "the $1 capture theme is busy: ${state:-unreadable}"; return 1; }
  case $1 in
    catalog-*|light) cp -- "$repo/themes/catalog/$name/theme.json" "$theme_file.tmp" || return 1 ;;
    dark) printf '{ "schemaVersion": 1, "name": "vgs", "tokens": {} }\n' >"$theme_file.tmp" ;;
    rounded) printf '{ "schemaVersion": 1, "name": "rounded", "tokens": { "radius": { "sm": 6, "md": 12, "lg": 16 } } }\n' >"$theme_file.tmp" ;;
  esac
  mv -T -- "$theme_file.tmp" "$theme_file" || return 1
  expect_poll "the $1 theme ($name) is published" "$name" ipc smoke themeName
}

capture_theme_check() { # MODE ACTUAL
  local want
  want="$(capture_mode_name "$1")" || return 1
  [[ $2 == "$want" ]] || { fail "capture-theme: mode=$1 actual=$2 expected=$want"; return 1; }
}

# Sample before opening the scene: a modal scrim changes the displayed
# pixel, so its colour cannot identify the desktop behind it.
scene_desktop() { # SCENE MODE
  local sample enabled
  bg_state_names "$repo/themes/vgs/backgrounds/black.png" || return 1
  enabled="$(plugin_enabled vgs.themes)" || return 1
  case $enabled in
    True)
      expect_poll "the $1 $2 desktop image is ready" "$repo/themes/vgs/backgrounds/black.png ready" background_image_on "$main_name"
      expect_poll "the $1 $2 desktop draws black" 000000 pixel 100 100 ;;
    False) expect_poll "the $1 $2 desktop has no Themes background" False record_exists vgs.themes ;;
    *) fail "the $1 $2 background owner's enablement is unreadable: $enabled"; return 1 ;;
  esac
  sample="$(pixel 100 100)" || return 1
  [[ $sample =~ ^[0-9a-f]{6}$ && ( $enabled == False || $sample == 000000 ) ]] || { fail "the $1 $2 desktop sample is $sample"; return 1; }
  printf '%s\t%s\t%s\t100\t100\t%s\n' "$1" "$2" "$capture_source" "$sample" >>"$SHOT_DIR/desktop.tsv"
  printf 'sandbox-shots: desktop scene=%s mode=%s source=%s sample=100,100 rgb=%s\n' "$1" "$2" "$capture_source" "$sample"
}

# The gallery's field in error, scrolled to a third of the way down the
# view and clicked, so the shot shows its focus ring in the error colour.
gallery_error_focus() { # MODE
  local box y x
  ipc smoke scrollTo "$gallery_kind" vgs.gallery 0 >/dev/null || { fail "the gallery did not scroll to its top"; return; }
  box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery TextField taken)"
  [[ $box == \[* ]] || { fail "the gallery's field in error has no box: $box"; return; }
  y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 200))' "$box")"
  ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y" >/dev/null || { fail "the gallery did not scroll to its field in error"; return; }
  read -r x y < <(window_point "$gallery_surface" "$gallery_kind" vgs.gallery TextField taken) || { fail "the gallery's field in error has no box on the output"; return; }
  if hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the field in error holds the keyboard" true ipc smoke activeFocusIn "$gallery_kind" vgs.gallery
    take_posed "gallery-$1-error-focus"
  else
    fail "the click on the gallery's field in error failed"
  fi
  park_pointer
}

# The gallery's menu opened from its button, the pointer on its first
# entry, 20 px under the button, which highlights it.
gallery_menu_current() { ipc smoke menus "$gallery_kind" vgs.gallery | py_reply 'import json,sys; m=[x for x in json.load(sys.stdin) if x["opened"]]; print(json.dumps(m[0]["current"]) if len(m) == 1 else "open=%d" % len(m))'; }
gallery_menu_first() { # MODE
  local box y x
  ipc smoke scrollTo "$gallery_kind" vgs.gallery 0 >/dev/null || { fail "the gallery did not scroll to its top"; return; }
  if ! box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery Button "Open a menu")" || [[ $box != \[* ]]; then fail "the gallery's menu button has no box: ${box:-}"; return; fi
  y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 200))' "$box")"
  ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y" >/dev/null || { fail "the gallery did not scroll to its menu button"; return; }
  read -r x y < <(window_point "$gallery_surface" "$gallery_kind" vgs.gallery Button "Open a menu") || { fail "the gallery's menu button has no box on the output"; return; }
  if hover "$((x - 1))" "$y" && click "$x" "$y" && box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery Button "Open a menu")"; then
    read -r x y < <(at_centre "$gallery_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(json.dumps([r[0], r[1] + r[3], 80, 40]))' "$box")")
    # Opening disarms the pointer, which takes the highlight once it moves
    # over the menu: two motions onto the entry.
    hover "$((x - 6))" "$y" && hover "$x" "$y" || fail "the hover on the gallery menu's first entry failed"
    expect_poll "the pointer highlights the gallery menu's first entry" '"Rescan plugins"' gallery_menu_current
    take_posed "gallery-$1-menu"
    type_keys -k Escape || fail "sending Escape to the gallery's menu failed"
  else
    fail "the click on the gallery's menu button failed"
  fi
  park_pointer
}

# The gallery's Folder field, a PathField, with its picker open and the
# keyboard on its first folder. The picker opens on the home StandardPaths
# names; where that reads as a file URL the folder model does not find, it
# lists the shell's working directory, the tree root, so its rows are read
# by the tree's own shell folder, or else by a folder planted in the
# sandbox home, which holds hidden ones only. Rows are found by their
# names' Text, whatever row type the tree draws them with.
gallery_picker_folder=Projects
gallery_picker_shown() {
  local name
  for name in shell "$gallery_picker_folder"; do
    [[ $(ipc smoke popupItemGeometry "$gallery_kind" vgs.gallery "" "" QQuickText "$name") == \[* ]] && { echo shown; return; }
  done
  echo closed
}
gallery_folder_picker() { # MODE
  local box y planted=""
  if [[ ! -e $home/$gallery_picker_folder ]]; then
    mkdir -- "$home/$gallery_picker_folder" && planted="$home/$gallery_picker_folder" || fail "the picker's folder was not planted"
  fi
  ipc smoke scrollTo "$gallery_kind" vgs.gallery 0 >/dev/null || fail "the gallery did not scroll to its top"
  if box="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery Button Browse)" && [[ $box == \[* ]]; then
    y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 200))' "$box")"
    ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y" >/dev/null || fail "the gallery did not scroll to its Browse button"
    if click_in "$gallery_surface" "$gallery_kind" vgs.gallery Button Browse; then
      expect_poll "the folder picker lists its folders" shown gallery_picker_shown
      park_pointer
      take_posed "gallery-$1-folder-picker"
      type_keys -k Escape || fail "sending Escape to the folder picker failed"
      expect_poll "the folder picker closes" closed gallery_picker_shown
    else
      fail "the click on the gallery's Browse button failed"
    fi
  else
    fail "the gallery's Browse button has no box: ${box:-}"
  fi
  park_pointer
  [[ -z $planted ]] || rmdir -- "$planted" || fail "the picker's folder was not removed"
}

# The gallery's Lists section, which lies past gallery_pages, one shot per
# page as the pages above take them, then its KeyNav list focus example
# holding the keyboard. Both preview focus, so the pointer is parked and
# the chrome posed.
gallery_lists() { # MODE
  local span top bottom at cy ch h y page=1
  span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery Lists)"
  [[ $span == \[* ]] || { fail "the gallery Lists section could not be read: $span"; return; }
  read -r top bottom _ _ < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$span")
  y=$top
  park_pointer
  while :; do
    at="$(ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y")" || at=""
    [[ $at == \[* ]] || { fail "the gallery did not scroll to its Lists section: ${at:-no reply}"; return; }
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    take_posed "gallery-$1-lists-p$page"
    (( cy + h < bottom && cy + h < ch )) || break
    y=$(( cy + h - 40 )); page=$(( page + 1 ))
  done
  expect "the gallery's KeyNav list takes focus" focused ipc smoke focusExample "$gallery_kind" vgs.gallery "KeyNav list"
  take_posed "gallery-$1-keynav-list"
}

# One shot per page of the gallery's scrolling list, a page's height less
# 40 px apart so each page repeats the last lines of the one before, up to
# gallery_pages pages.
gallery_pages=12
# The Feedback section's first five pages, from its top.
scene_gallery-callouts() { # MODE
  local page y span at cy ch h
  expect "the gallery summons for its notices" ok ipc shell summon "$gallery_kind" vgs.gallery '{}'
  expect_poll "the gallery maps its surface for its notices" 1 surface_count "$gallery_surface"
  span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery Feedback)" || span=unread
  if [[ $span != "["* ]]; then fail "the gallery Feedback section could not be read: $span"; return; fi
  y="$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[0]) - 12))' "$span")"
  for page in 1 2 3 4 5; do
    at="$(ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y")" || at=""
    if [[ $at != "["* ]]; then fail "the gallery did not scroll: ${at:-no reply}"; return; fi
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    take "gallery-callouts-$1-p$page"
    y=$(( cy + h - 40 ))
  done
  expect "the gallery hides after its notices" ok ipc shell hide "$gallery_kind" vgs.gallery
}
scene_gallery() { # MODE
  local page=1 y=0 at cy ch h span focus_shown message_focus_shown
  expect "the gallery summons" ok ipc shell summon "$gallery_kind" vgs.gallery '{}'
  expect_poll "the gallery maps its surface" 1 surface_count "$gallery_surface"
  expect_poll "the gallery draws every component" '[]' ipc smoke galleryMissing "$gallery_kind" vgs.gallery
  while (( page <= gallery_pages )); do
    at="$(ipc smoke scrollTo "$gallery_kind" vgs.gallery "$y")" || at=""
    if [[ $at != "["* ]]; then fail "the gallery did not scroll: ${at:-no reply}"; break; fi
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery Focus)" &&
      focus_shown="$(python3 -c 'import json,sys; s=json.loads(sys.argv[1]) if sys.argv[1].startswith("[") else []; print(len(s) == 4 and s[0] < s[2] + s[3] and s[1] > s[2])' "$span")" || {
        fail "the gallery Focus section could not be read"; break;
      }
    message_focus_shown=False
    if tree_has shell/plugins/vgs.gallery/Gallery.qml 'title: "Message rows"'; then
      span="$(ipc smoke sectionSpan "$gallery_kind" vgs.gallery "Message rows")" &&
        message_focus_shown="$(python3 -c 'import json,sys; s=json.loads(sys.argv[1]) if sys.argv[1].startswith("[") else []; print(len(s) == 4 and s[0] < s[2] + s[3] and s[1] > s[2])' "$span")" || {
          fail "the gallery Message rows section could not be read"; break;
        }
    fi
    # Focus and Message rows deliberately preview keyboard focus. Pose
    # only their measured viewports; other pages keep the chrome check.
    if [[ $title_inventory == true || $focus_shown == True || $message_focus_shown == True ]]; then
      [[ $title_inventory == true ]] || park_pointer
      take_posed "gallery-$1-p$page"
    else
      take "gallery-$1-p$page"
    fi
    (( cy + h < ch )) || break
    y=$(( cy + h - 40 )); page=$(( page + 1 ))
  done
  if [[ $title_inventory == true ]]; then
    ipc smoke titledPaneScrollEnd "$gallery_kind" vgs.gallery >/dev/null || fail "the Gallery's final row was not reached"
    take_posed "gallery-$1-last-row"
  fi
  gallery_lists "$1"
  gallery_error_focus "$1"
  gallery_menu_first "$1"
  gallery_folder_picker "$1"
  if [[ $title_inventory == true ]]; then
    ipc smoke revealText "$gallery_kind" vgs.gallery Button "Open a popover" >/dev/null || fail "the Gallery popover launcher was not revealed"
    click_in "$gallery_surface" "$gallery_kind" vgs.gallery Button "Open a popover" || fail "the Gallery title popover did not open"
    gallery_title_popover() { ipc smoke titleInventory | py_reply 'import json,sys; print(any(row["opened"]["title"]=="A popover" for row in json.load(sys.stdin)))'; }
    expect_poll "the Gallery popover title is visible" True gallery_title_popover
    take_posed "gallery-$1-titled-popover-opened"
    type_keys -k Escape || fail "the Gallery title popover did not close"
    expect_poll "the Gallery title popover closes" False gallery_title_popover
    ipc smoke revealText "$gallery_kind" vgs.gallery Button "Open modal dialog" >/dev/null || fail "the Gallery modal launcher was not revealed"
    click_in "$gallery_surface" "$gallery_kind" vgs.gallery Button "Open modal dialog" || fail "the Gallery modal did not open"
    gallery_title_modal() { layer_count vgs:dialog; }
    expect_poll "the Gallery titled modal maps" 1 gallery_title_modal
    take_posed "gallery-$1-titled-modal-opened"
    type_keys -k Tab || fail "native Tab in the Gallery modal failed"
    take_posed "gallery-$1-titled-modal-tab"
    type_keys -k Escape || fail "the Gallery titled modal did not close"
    expect_poll "the Gallery titled modal closes" 0 gallery_title_modal
  fi
  expect "the gallery hides" ok ipc shell hide "$gallery_kind" vgs.gallery
  expect_poll "the gallery's surface is gone" 0 surface_count "$gallery_surface"
}

settings_page() { ipc smoke readInstance "$settings_kind" vgs.settings page; }
settings_menu_hovered() { ipc smoke menus "$settings_kind" vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0].get("barHovered") is True)'; }
settings_menu_highlighted() { ipc smoke menus "$settings_kind" vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0]["current"] is not None)'; }
settings_menu_open() { ipc smoke menus "$settings_kind" vgs.settings | python3 -c 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0]["opened"])'; }
# Whether the pointer took the title's menu's highlight from the checked
# entry, which opening highlights.
settings_menu_pointed() { ipc smoke menus "$settings_kind" vgs.settings | py_reply 'import json,sys; m=json.load(sys.stdin); print(len(m) == 1 and m[0]["current"] is not None and m[0]["current"] not in m[0]["checked"])'; }
# The page's one scroll area as the probe reads it.
settings_scroll() { ipc smoke scrollAreas "$settings_kind" vgs.settings | python3 -c 'import json,sys; a=json.load(sys.stdin); print(json.dumps(a[0]) if len(a) == 1 else "areas=%d" % len(a))'; }
# settings_scroll_set Y: the page's scroll area moved to contentY Y through
# the probe's scrollTo, held inside its content; prints where it landed.
settings_scroll_set() { # Y
  ipc smoke scrollTo "$settings_kind" vgs.settings "$1" | py_reply 'import json,sys; print(int(json.load(sys.stdin)[0]))'
}
# settings_bar_box AREA: the bar of AREA, a settings_scroll reading, on
# the output as [x, y, w, h]: its window box plus the window's place.
settings_bar_box() { # AREA
  local box
  box="$(surface_box "$settings_surface")" && [[ $box == \[* ]] || { echo "window=${box:-unread}"; return 1; }
  python3 -c 'import json,sys; o=json.loads(sys.argv[1]); b=json.loads(sys.argv[2])["bar"]; print(json.dumps([o[0] + b[0], o[1] + b[1], b[2], b[3]]))' "$box" "$1"
}
# shot_region_same A B BOX: `same` when shots A and B, PNGs under SHOT_DIR,
# hold the same pixels in BOX, [x, y, w, h] in logical pixels of the
# output, in device pixels with its edges rounded outward as record_item
# rounds them; else `differ pixels=N`.
shot_region_same() { # A B BOX
  python3 -c 'import json,math,sys
from PIL import Image
x, y, w, h = json.loads(sys.argv[3]); s = int(sys.argv[4])
left, top = math.floor(x * s), math.floor(y * s)
box = (left, top, math.ceil((x + w) * s), math.ceil((y + h) * s))
a, b = (Image.open(path).convert("RGBA").crop(box).tobytes() for path in sys.argv[1:3])
if a == b:
    print("same")
else:
    print("differ pixels=%d" % sum(a[i:i + 4] != b[i:i + 4] for i in range(0, len(a), 4)))' "$SHOT_DIR/$1.png" "$SHOT_DIR/$2.png" "$3" "$scale"
}
settings_drag_page_down() { # LABEL
  local area tx ty
  if area="$(settings_scroll)" && [[ $area == \{* ]]; then
    read -r tx ty < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])["thumb"]))' "$area")")
    drag "$tx" "$ty" "$tx" "$((ty + 120))" || { fail "the drag on $1's thumb failed"; return 1; }
    hover "$tx" "$((ty + 120))" || { fail "the hover on $1's dragged thumb failed"; return 1; }
    expect_poll "the drag on $1's thumb scrolls it down" False settings_at_top
    [[ $(settings_at_top) == False ]]
    return
  fi
  fail "$1 scroll area is unreadable: ${area:-}"
  return 1
}
# settings_page_fit: `overflows` when the page's one scroll area holds
# content taller than its view by the half pixel ScrollBar.qml's `needed`
# counts, with its bar shown, and `fits` when it does not, with its bar
# hidden; a bar that disagrees with the heights, or an unreadable area,
# answers what was read.
settings_page_fit() {
  local area
  area="$(settings_scroll)" || return
  [[ $area == \{* ]] || { echo "area=${area:-unread}"; return 0; }
  python3 -c 'import json,sys
a = json.loads(sys.argv[1])
over = a["contentHeight"] - a["height"] >= 0.5
print(("overflows" if over else "fits") if over == a["barVisible"] else "contentHeight=%s height=%s barVisible=%s" % (a["contentHeight"], a["height"], a["barVisible"]))' "$area"
}
# settings_page_settled: `settled` once settings_page_fit reads overflows or
# fits, else that reading: a card still growing toward its page holds its
# bar hidden over an overflow (Pane.cardGrowing).
settings_page_settled() {
  local fit
  fit="$(settings_page_fit)" || return
  case $fit in overflows | fits) echo settled ;; *) echo "$fit" ;; esac
}
# settings_scrolled_shot MODE NAME LABEL: the shown page dragged down its
# bar as settings-MODE-NAME-scrolled when it overflows its view; a page that
# fits takes no scrolled shot, since a drag there moves nothing.
settings_scrolled_shot() {
  local fit
  expect_poll "$3's fit settles" settled settings_page_settled
  fit="$(settings_page_fit)"
  case $fit in
    overflows) if settings_drag_page_down "$3"; then take "settings-$1-$2-scrolled"; fi ;;
    fits) ok "$3 fits its view: no settings-$1-$2-scrolled shot" ;;
    *) fail "$3's fit is unreadable: $fit" ;;
  esac
}
settings_at_top() { settings_scroll | python3 -c 'import json,sys; t=sys.stdin.read(); a=json.loads(t) if t.startswith("{") else None; print(a is not None and int(a["contentY"]) == 0)'; }
settings_close() {
  expect "the Settings window closes" ok ipc shell hide "$settings_kind" vgs.settings
  expect_poll "the Settings window is gone" 0 settings_count
}
# settings_section HEADING [SCOPE_TYPE SCOPE_TEXT] TYPE TEXT: the page's
# section headed HEADING, through the item TYPE TEXT, inside the first
# shown SCOPE_TYPE that draws SCOPE_TEXT when one is named, in its scroll
# area's content coordinates, as
# `START END HEIGHT`: the heading's top, that item's bottom, and the area's
# height. The bar spans the area, so its top is the area's.
settings_section() {
  local area header last
  area="$(settings_scroll)" && [[ $area == \{* ]] || { echo "area=${area:-unread}"; return 1; }
  header="$(ipc smoke windowGeometry "$settings_kind" vgs.settings SectionHeader "$1")" && [[ $header == \[* ]] || { echo "heading=${header:-unread}"; return 1; }
  if [[ $# -eq 5 ]]; then last="$(ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$2" "$3" "$4" "$5")"
  else last="$(ipc smoke windowGeometry "$settings_kind" vgs.settings "$2" "$3")"
  fi
  [[ $last == \[* ]] || { echo "last-line=${last:-unread}"; return 1; }
  python3 -c 'import json,sys
a, h, l = (json.loads(v) for v in sys.argv[1:4])
top, y = a["bar"][1], a["contentY"]
print(int(h[1] - top + y), int(l[1] + l[3] - top + y), int(a["height"]))' "$area" "$header" "$last"
}
# settings_scroll_to Y: the page's scroll area moved to about contentY Y,
# held inside its content, by dragging its bar's thumb as the scrolled
# probe page's shot does: the thumb travels the bar less its own length
# while the content travels its height less the area's.
settings_scroll_to() {
  local area move tx ty
  area="$(settings_scroll)" && [[ $area == \{* ]] || return 1
  move="$(python3 -c 'import json,sys
a, want = json.loads(sys.argv[1]), int(sys.argv[2])
most = a["contentHeight"] - a["height"]
travel = a["bar"][3] - a["thumb"][3]
print(0 if most <= 0 or travel <= 0 else round((max(0, min(want, most)) - a["contentY"]) * travel / most))' "$area" "$1")" || return 1
  [[ $move -ne 0 ]] || return 0
  read -r tx ty < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])["thumb"]))' "$area")") || return 1
  drag "$tx" "$ty" "$tx" "$((ty + move))"
}
# Whether every status row of plugin ID's page is reported.
page_reported() { # ID
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | python3 -c 'import json,sys; r=[p for p in json.load(sys.stdin) if p["id"] == sys.argv[1]]; print(len(r) == 1 and len(r[0]["status"]) > 0 and all(s["report"] == "reported" for s in r[0]["status"]))' "$1"
}
# `ready` once the Jarvis service's first child has answered hello, as the
# probe reads it (jarvisProcess in scripts/smoke/Probe.qml); a restart
# never counts.
jarvis_started() { ipc smoke jarvisProcess | py_reply 'import json,sys; d=json.load(sys.stdin); print("ready" if d["retries"] == 0 and d["lifetime"]["kind"] == "ready" else "retries=%d kind=%s" % (d["retries"], d["lifetime"]["kind"]))'; }
# Whether the Jarvis page's Status rows draw its readiness row as ready.
jarvis_page_ready() { ipc smoke itemTexts "$settings_kind" vgs.settings StatusRow | py_reply 'import json,sys; print(any("Jarvis readiness" in r and "Jarvis is ready; microphone is off" in r for r in json.load(sys.stdin)))'; }
jarvis_shot_requirement_standins=()
jarvis_setup_requirements() {
  local commands command
  jarvis_shot_requirement_standins=()
  commands="$(python3 - "$repo/shell/plugins/vgs.jarvis/manifest.json" <<'PY'
import json,sys
with open(sys.argv[1]) as source:
    manifest=json.load(source)
for row in manifest["requirements"]:
    if not row.get("optional", False) and "command" in row:
        print(row["command"])
PY
)" || return 1
  while IFS= read -r command; do
    [[ $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command"
    chmod 755 "$shim/$command"
    jarvis_shot_requirement_standins+=("$command")
  done <<<"$commands"
}
jarvis_restore_requirements() {
  local command
  for command in "${jarvis_shot_requirement_standins[@]}"; do
    rm -f -- "${shim:?}/$command"
  done
  rescan "the Jarvis console requirement stand-ins are removed"
}
jarvis_notice_close() {
  jarvis_setup_requirements || { fail "the Jarvis requirement stand-ins are not written"; return 1; }
  rescan "the scan that finds Jarvis's required commands"
  expect_poll "the scan that finds Jarvis's required commands closes its notice" 0 layer_count vgs:notice
  jarvis_restore_requirements
}
# slack_section: the section that draws the Slack tokens, through Globex's
# action that takes one.
slack_section() {
  local heading
  # A stored key list attached to a setting draws in that field's group.
  heading="$(status_row vgs.notifications slackTokens | py_reply 'import json,sys
row=json.load(sys.stdin)
if row.get("setting"):
    manifest=json.load(open(sys.argv[1]))
    print(manifest["schema"][row["setting"]].get("group", ""))
else:
    print("Setup" if row.get("setup") or row.get("step") else row.get("group") or "Status")' "$tree/shell/plugins/vgs.notifications/manifest.json")" || return 1
  settings_section "$heading" StatusLine "Globex" RowAction "$keys_action"
}
# The setup steps of D061 on the open Settings window: Globex's Add key with
# its masked field typed into, the status fixture's Set up token and Install
# the tool, Automations' Enable while logged out, Agent Warden's Set up, and
# Themes' Install browser theming once the chromium target ships. A tool a
# plugin requires installs from Requirements, which setup-tab's and
# traffic's requirements shots show.
# step_offered ID KEY: whether plugin ID's Settings page offers the step of
# its status entry KEY.
step_offered() { status_row "$1" "$2" | py_reply 'import json,sys; r=json.load(sys.stdin); print(str(bool(r["action"] and r["action"]["offered"])).lower())'; }
# step_shot MODE ID KEY LABEL NAME: plugin ID's page, on the tab that draws
# its entry KEY, with that entry's action LABEL scrolled into
# view, as setup-MODE-NAME. A host where the step is not offered, such as
# one whose scene stood in the command the button installs, skips the shot
# and says so.
step_shot() {
  local shown offered=false control _
  expect "the window opens the $2 page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$2"
  expect_poll "the $2 page is shown" "\"$2\"" settings_page
  page_status "$2" "$3"
  # expect_poll's own window, 5 s at 0.2 s.
  for _ in $(seq 1 25); do
    [[ $(step_offered "$2" "$3") == true ]] && { offered=true; break; }
    sleep 0.2
  done
  if ! "$offered"; then
    ok "skipped setup-$1-$5: $2 offers no $4 here"
    return 0
  fi
  # The page draws its first open step's action as its one primary Button
  # and every other as a RowAction (Steps.markPrimary), and reveals only a
  # shown one, so the step's action is whichever of the two is revealed.
  for control in Button RowAction; do
    shown="$(ipc smoke revealText "$settings_kind" vgs.settings "$control" "$4")" || shown=unread
    [[ $shown != absent ]] && break
  done
  [[ $shown =~ ^[0-9.]+$ ]] || { fail "the $4 button was not revealed: $shown"; return 0; }
  park_pointer
  take "setup-$1-$5"
}
scene_setup_steps() { # MODE
  local section start end height
  if section="$(slack_section)"; then
    read -r start end height <<<"$section"
    settings_scroll_to "$((start - 12))" || fail "the scroll to the Slack section failed"
  fi
  settings_press --type RowAction "$keys_action" StatusLine "Globex" || fail "the click on Globex's $keys_action failed"
  type_keys "xoxp-shot-token" || fail "typing into the masked field failed"
  park_pointer
  take_posed "setup-$1-slack-connect"
  type_keys -k Escape || fail "sending Escape to the masked field failed"
  expect "the status fixture publishes its token absent" ok ipc acme.status invoke set 'token="absent"'
  expect "the status fixture publishes a check that offers its install" ok ipc acme.status invoke set 'check={"tone":"warning","text":"Tool missing","action":true}'
  expect "the window opens the status fixture's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.status
  expect_poll "the status fixture's page is shown" '"acme.status"' settings_page
  page_details
  park_pointer
  take "setup-$1-actions"
  # The harness's loginctl sentinel answers lingering off on every host, so
  # the step is always offered and step_shot never skips it.
  expect_poll "Automations offers Enable while logged out" true step_offered vgs.automations linger
  step_shot "$1" vgs.automations linger "Enable while logged out" automations
  # Set up is offered while vsys is present: a stand-in that runs nothing
  # stands for it, and goes again after the shot, so the next mode starts
  # from the same PATH.
  local vsys_stood=false
  if [[ ! -e $shim/vsys ]]; then
    printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/vsys"
    chmod 755 "$shim/vsys"
    vsys_stood=true
    tree_rescan "a rescan after the stand-in vsys arrives starts"
  fi
  step_shot "$1" vgs.agent-warden setup "Set up" warden-set-up
  if "$vsys_stood"; then
    rm -f -- "${shim:?}/vsys"
    tree_rescan "a rescan after the stand-in vsys goes starts"
  fi
  step_shot "$1" vgs.themes browserTheming "Install browser theming" browser-theming
}
# The Settings window: the list opened from the gear, then with the
# pointer on a row the selection is not on, the pointer on the
# gear; a search nothing matches; a plugin page with many grouped settings at its top, with a typed
# value over its save bar, under the prompt the back button then raises, dragged down
# its scroll bar, scrolled a third and two thirds down, which match on the
# settled bar's region, and with its Label select open, then with the
# pointer on an entry that is not the choice; a plugin with keys; the
# automations' page at its Status section; the Jarvis page with its
# daemon ready; the Scratchpads page at its Pads section, holding one pad; the
# title's menu open with the pointer on its first entry, and scrolled half
# an entry; the notifications' page scrolled to its
# Slack token rows, over two shots when they are taller than the page; and
# the list and a page on a monitor narrower than the window's width token.
settings_empty() {
  local box
  box="$(ipc smoke itemGeometry "$settings_kind" vgs.settings Label 'No plugin matches "zzqxv"')" || return
  [[ $box == \[* ]] && echo shown || echo hidden
}
scene_settings() { # MODE
  # A section shot keeps its heading margin px below the area's top edge.
  local area at bar title x y row section start end height half margin=12
  click_centre "$(bar_key)" vgs.settings || fail "the click on the gear failed"
  expect_poll "the gear opens the Settings window" 1 settings_count
  expect_poll "the Settings window holds the keyboard" true ipc smoke activeFocusIn "$settings_kind" vgs.settings
  expect "the Settings window's root takes the focus for the list image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "settings-$1-list"
  # The pointer resting on a row the selection is not on: the list's one
  # hover (docs/architecture/design-system.md § Motion). The row is the
  # list's first one the keyboard has not highlighted, so it is on the
  # list's first screen: the rows sort by id, and the world's fixtures
  # can push a row chosen by name below it.
  if row="$(ipc smoke itemValues "$settings_kind" vgs.settings "$list_row" text,highlighted,index,visible | py_reply 'import json,sys
rows=sorted((r for r in json.load(sys.stdin) if r["visible"] is True and r["highlighted"] is False), key=lambda r: r["index"])
print(rows[0]["text"] if rows else "none")')" && [[ $row != none ]]; then
    hover_on "the pointer rests on the Plugins list's $row row" "$settings_kind" vgs.settings "$list_row" "$row" "$settings_surface" && take_posed "settings-$1-list-hover"
  else
    fail "the Plugins list has no row the selection is not on: $row"
  fi
  park_pointer
  ipc smoke invokeInstance "$settings_kind" vgs.settings open '{}' >/dev/null || fail "the Settings search did not regain focus"
  # A search nothing matches: the empty state and its way back.
  type_keys "zzqxv" || fail "typing a search nothing matches failed"
  expect_poll "the list shows its empty state" shown settings_empty
  expect "the Settings window's root takes the focus for the empty image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "settings-$1-empty"
  ipc smoke invokeInstance "$settings_kind" vgs.settings open '{}' >/dev/null || fail "the Settings search did not regain focus after the empty image"
  if "$has_clear_search"; then
    if read -r x y < <(window_point "$settings_surface" "$settings_kind" vgs.settings Button "Clear search") && hover "$((x - 1))" "$y" && click "$x" "$y"; then :; else fail "the click on Clear search failed"; fi
  else
    type_keys -k BackSpace -k BackSpace -k BackSpace -k BackSpace -k BackSpace || fail "erasing the search failed"
  fi
  expect_poll "the search is empty again" '""' ipc smoke readShownDescendant "$settings_kind" vgs.settings TextField text
  park_pointer
  # The gear draws no text, so it is found by its label.
  if at="$(centre_of "$(ipc smoke labelledGeometry "$(bar_key)" vgs.settings "$gear_type" "$settings_name")")" && [[ $at != none ]]; then
    read -r x y <<<"$at"
    if hover "$((x - 6))" "$y" && hover "$x" "$y" \
      && expect_poll "the gear shows its hover" true ipc smoke readDescendant "$(bar_key)" vgs.settings "$gear_type" hovered; then take_posed "settings-$1-gear"; else fail "the hover on the gear failed"; fi
  else
    fail "the gear has no box"
  fi
  park_pointer
  expect "the window opens the probe's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
  expect_poll "the probe's page is shown" '"acme.probe"' settings_page
  take "settings-$1-page"
  park_pointer
  # An unsaved edit: the save bar under the page, then the prompt the back
  # button raises, answered Discard through the window, as its button
  # answers, whatever holds the keyboard; the page is then opened again.
  if "$has_save_bar"; then
    settings_unsaved() { ipc smoke readDescendant "$settings_kind" vgs.settings SaveBar dirty; }
    settings_prompt() { ipc smoke dialogCard "$settings_kind" vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin)["shown"])'; }
    if [[ $(ipc smoke invokeInstance "$settings_kind" vgs.settings holdField '{"id":"acme.probe","key":"gap","text":"12"}') == \[* ]]; then
      expect_poll "the typed Gap shows the save bar" true settings_unsaved
      take_posed "settings-$1-unsaved"
      expect "the back button is held by the unsaved edit" "refused: unsaved=acme.probe" ipc smoke invokeInstance "$settings_kind" vgs.settings back ''
      expect_poll "the back button raises the prompt" True settings_prompt
      take "settings-$1-leave-prompt"
      ipc smoke invokeInstance "$settings_kind" vgs.settings answer discard >/dev/null || fail "answering the prompt Discard failed"
      expect_poll "Discard closes the prompt" False settings_prompt
      expect_poll "Discard leaves the page for the list" '""' settings_page
      expect "the window opens the probe's page again" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
      expect_poll "the probe's page is shown again" '"acme.probe"' settings_page
    else
      fail "the probe's Gap field took no edit"
    fi
  fi
  # The page opened again grows its card toward its content, and the card
  # holds its bar hidden until it lands (Pane.cardGrowing), so the thumb is
  # dragged once the page reads as overflowing with its bar shown.
  expect_poll "the probe's page fit settles" settled settings_page_settled
  if [[ $(settings_page_fit) == overflows ]] && settings_drag_page_down "the probe's page"; then
    take "settings-$1-page-scrolled"
    # Two captures of the page, each taken right after a scroll restarts
    # the bar's fade delay, a third and two thirds down its content: take
    # waits for the bar to settle, so both match on its region.
    if area="$(settings_scroll)" && [[ $area == \{* ]] && [[ $(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["barVisible"])' "$area") == True ]] \
      && at="$(python3 -c 'import json,sys; a=json.loads(sys.argv[1]); print(int(a["contentHeight"] - a["height"]))' "$area")" \
      && bar="$(settings_bar_box "$area")"; then
      expect "the page scrolls a third down" "$((at / 3))" settings_scroll_set "$((at / 3))"
      take "settings-$1-page-third"
      expect "the page scrolls two thirds down" "$((2 * at / 3))" settings_scroll_set "$((2 * at / 3))"
      take "settings-$1-page-two-thirds"
      expect "the two scrolled captures match on the scroll bar's region" same shot_region_same "settings-$1-page-third" "settings-$1-page-two-thirds" "$bar"
    else
      fail "the scrolled probe's page bar is unreadable: ${area:-} ${bar:-}"
    fi
  elif [[ $(settings_page_fit) == fits ]]; then
    ok "the probe's page fits its view: no scrolled probe shots"
  fi
  park_pointer
  # The probe's Label preset select, scrolled into view and opened by clicking
  # the chevron end of the dropdown box.
  local field
  if field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"acme.probe","key":"label"}')" && [[ $field == \[* ]] \
    && area="$(settings_scroll)" && [[ $area == \{* ]] \
    && settings_scroll_to "$(python3 -c 'import json,sys; f, a = json.loads(sys.argv[1]), json.loads(sys.argv[2]); print(int(f[1] - a["bar"][1] + a["contentY"]) - 60)' "$field" "$area")" \
    && field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"acme.probe","key":"label"}')" && [[ $field == \[* ]] \
    && read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); h=json.loads(sys.argv[2]); print(json.dumps([r[0] + r[2] - 40, r[1], 40, h]))' "$field" "$(ipc smoke themeValue row.height)")") \
    && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the Label select opens its list" true ipc smoke readShownDescendant "$settings_kind" vgs.settings Select listOpen
    take_posed "settings-$1-select"
    # The pointer on Beta, the second entry, which is not the choice. A
    # window's popup knows no place on the output, so the entry is found
    # from the field the list opens `select.gap` under: the click point is
    # the field's centre. A tree whose Select builds its entries on
    # MenuItem names them so; an older one draws an inline ItemDelegate.
    local select_entry=QQuickItemDelegate tf_height select_gap entry_height bx by
    ! tree_has shell/Ui/controls/Select.qml "delegate: MenuItem" || select_entry=MenuItem
    if tf_height="$(ipc smoke themeValue textField.height)" && select_gap="$(ipc smoke themeValue select.gap)" && entry_height="$(ipc smoke themeValue menu.item.height)" \
      && read -r bx by < <(python3 -c 'import sys; x, y, f, g, e = map(float, sys.argv[1:]); print(int(x - 120), int(y + f / 2 + g + 1.5 * e))' "$x" "$y" "$tf_height" "$select_gap" "$entry_height") \
      && hover "$((bx - 6))" "$by" && hover "$bx" "$by" \
      && expect_poll "the pointer rests on the Label select's Beta entry" true ipc smoke popupItemHovered "$settings_kind" vgs.settings "" "" "$select_entry" Beta; then
      take_posed "settings-$1-select-hover"
    else
      fail "the pointer did not rest on the Label select's Beta entry"
    fi
    type_keys -k Escape || fail "sending Escape to the Label select failed"
    expect_poll "the Label select closes its list" false ipc smoke readShownDescendant "$settings_kind" vgs.settings Select listOpen
  else
    fail "the probe's Label field is unreadable: ${field:-}"
  fi
  park_pointer
  expect "the window opens the launcher's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.launcher
  expect_poll "the launcher's page is shown" '"vgs.launcher"' settings_page
  if section="$(settings_section Keys KeyField 'Open or close the launcher')"; then
    read -r start _ _ <<<"$section"
    settings_scroll_to "$((start - margin))" || fail "the scroll to the Keys section failed"
  else
    fail "the launcher's Keys section is unreadable: $section"
  fi
  park_pointer
  take "settings-$1-keys"
  ipc smoke scrollTo "$settings_kind" vgs.settings 0 >/dev/null || fail "the Keys screenshot did not restore its page's scroll"
  expect_poll "the Keys screenshot leaves the page at its top" True settings_at_top
  if "$has_agent_warden"; then
    expect "the window opens the Agent Warden page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.agent-warden
    expect_poll "the Agent Warden page is shown" '"vgs.agent-warden"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Agent Warden page did not scroll to the top"
    expect_poll "the Agent Warden page is at its top" True settings_at_top
    take "settings-$1-agent-warden"
    settings_scrolled_shot "$1" agent-warden "the Agent Warden page"
  fi
  if "$has_voice"; then
    if voice_dictates; then
      voice_stand_ins
    else
      cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'status --follow --extended --format json') printf '{"state":"idle","backend":"ONNX CPU","device":"default","model":"parakeet-tdt-0.6b-v3"}\n' ;;
  'config get engine --json') printf '{"value":"parakeet"}\n' ;;
  'config get parakeet.model --json') printf '{"value":"parakeet-tdt-0.6b-v3"}\n' ;;
  'info models --json') printf '{"engines":{"parakeet":{"models":[{"name":"parakeet-tdt-0.6b-v3","installed":false,"downloadable":true,"download_arg":"parakeet-tdt-0.6b-v3"}],"default":"parakeet-tdt-0.6b-v3"}},"verified":true}\n' ;;
  'info engines --json') printf '[{"name":"whisper","compiled":true,"active":false},{"name":"parakeet","compiled":true,"active":true}]\n' ;;
esac
EOF
      chmod 755 "$shim/voxtype"
    fi
    voice_bridge_stand_in
    rescan "the Voice voxtype stand-in is scanned"
    expect "enabling vgs.voice is allowed" ok ipc shell setPluginEnabled vgs.voice true
    expect_poll "vgs.voice is built" True record_exists vgs.voice
    expect "the window opens the Voice page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.voice
    expect_poll "the Voice page is shown" '"vgs.voice"' settings_page
    page_details
    expect_poll "the Voice setup row is reported" True page_reported vgs.voice
    settings_scroll_to 0 >/dev/null || fail "the Voice page did not scroll to the top"
    expect_poll "the Voice page is at its top" True settings_at_top
    park_pointer
    take "settings-$1-voice"
    expect "disabling vgs.voice is allowed" ok ipc shell setPluginEnabled vgs.voice false
    expect_poll "vgs.voice is gone" False record_exists vgs.voice
    voice_stand_ins_removed
    rm -f -- "${shim:?}/voxtype-audio-bridge"
    rescan "the Voice voxtype stand-in is removed"
  fi
  # The AI Usage page with its Sign in offered: the sandbox HOME holds no
  # account folder, so its helper runs no tool and sends no request.
  if "$has_ai_usage"; then
    expect "enabling vgs.ai-usage is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
    expect_poll "vgs.ai-usage is built" True record_exists vgs.ai-usage
    expect "the window opens the AI Usage page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.ai-usage
    expect_poll "the AI Usage page is shown" '"vgs.ai-usage"' settings_page
    # The manifest makes the sign-in entries optional steps, which the page
    # draws on its Setup tab under its one Setup section.
    page_status vgs.ai-usage claude
    expect_poll "the AI Usage sign-in rows are reported" True page_reported vgs.ai-usage
    # The Setup section's heading at the top, down to Codex's sign-in row.
    if section="$(settings_section Setup EntryRow Codex)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - margin))" || fail "the scroll to AI Usage's Setup section failed"
    else
      fail "AI Usage's Setup section is unreadable: $section"
    fi
    park_pointer
    take "settings-$1-ai-usage"
    expect "disabling vgs.ai-usage is allowed" ok ipc shell setPluginEnabled vgs.ai-usage false
    expect_poll "vgs.ai-usage is gone" False record_exists vgs.ai-usage
  fi
  # The Tray page at its top, its pinned and hidden lists empty: the sandbox
  # runs no tray app. The enablement is put back after the shot.
  local tray_found=unread
  if "$has_tray"; then
    tray_found="$(plugin_enabled vgs.tray)" || tray_found=unread
    [[ $tray_found == True || $tray_found == False ]] || fail "vgs.tray's enablement is unreadable: $tray_found"
  fi
  if [[ $tray_found != unread ]]; then
    if [[ $tray_found == False ]]; then
      expect "enabling vgs.tray is allowed" ok ipc shell setPluginEnabled vgs.tray true
      expect_poll "vgs.tray is built" True record_exists vgs.tray
    fi
    expect "the window opens the Tray page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.tray
    expect_poll "the Tray page is shown" '"vgs.tray"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Tray page did not scroll to the top"
    expect_poll "the Tray page is at its top" True settings_at_top
    park_pointer
    expect "the Settings window's root takes the focus for the Tray page" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    take "settings-$1-tray"
    if [[ $tray_found == False ]]; then
      expect "disabling vgs.tray is allowed" ok ipc shell setPluginEnabled vgs.tray false
      expect_poll "vgs.tray is gone" False record_exists vgs.tray
    fi
  fi
  # The Passwordless Sudo page at its top, its default duration field
  # shown. Its status read reaches the harness's tree, whose sudo is the
  # sentinel and which holds no root half. The enablement is put back after
  # the shot.
  local sudo_found=unread
  if "$has_sudo"; then
    sudo_found="$(plugin_enabled vgs.sudo)" || sudo_found=unread
    [[ $sudo_found == True || $sudo_found == False ]] || fail "vgs.sudo's enablement is unreadable: $sudo_found"
  fi
  if [[ $sudo_found != unread ]]; then
    if [[ $sudo_found == False ]]; then
      expect "enabling vgs.sudo is allowed" ok ipc shell setPluginEnabled vgs.sudo true
      expect_poll "vgs.sudo is built" True record_exists vgs.sudo
    fi
    expect "the window opens the Passwordless Sudo page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.sudo
    expect_poll "the Passwordless Sudo page is shown" '"vgs.sudo"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Passwordless Sudo page did not scroll to the top"
    expect_poll "the Passwordless Sudo page is at its top" True settings_at_top
    park_pointer
    expect "the Settings window's root takes the focus for the Passwordless Sudo page" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    take "settings-$1-sudo"
    if [[ $sudo_found == False ]]; then
      expect "disabling vgs.sudo is allowed" ok ipc shell setPluginEnabled vgs.sudo false
      expect_poll "vgs.sudo is gone" False record_exists vgs.sudo
    fi
  fi
  if "$has_bar_plugin"; then
    expect "the window opens the Bar page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.bar
    expect_poll "the Bar page is shown" '"vgs.bar"' settings_page
    settings_scroll_to 0 >/dev/null || fail "the Bar page did not scroll to the top"
    expect_poll "the Bar page is at its top" True settings_at_top
    take "settings-$1-bar"
    settings_scrolled_shot "$1" bar "the Bar page"
  fi
  # The automations' page at its top, the plugin enabled over the stand-ins
  # of automations_stand_ins in scripts/smoke/harness.sh, so no call
  # reaches the host's systemd user manager; the stand-ins removed after the shot, and the plugin disabled
  # again only when this scene enabled it, since the setup steps' shot below
  # reads the page of the plugin their setup enabled.
  local auto_found=unread
  if "$has_automations"; then
    auto_found="$(plugin_enabled vgs.automations)" || auto_found=unread
    [[ $auto_found == True || $auto_found == False ]] || fail "vgs.automations' enablement is unreadable: $auto_found"
  fi
  if [[ $auto_found != unread ]]; then
    automations_stand_ins "$sandbox/shots-automations-$1"
    tree_rescan "the automations' stand-ins are scanned"
    if [[ $auto_found == False ]]; then
      expect "enabling vgs.automations is allowed" ok ipc shell setPluginEnabled vgs.automations true
      expect_poll "vgs.automations is built" True record_exists vgs.automations
    fi
    expect "the window opens the automations' page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.automations
    expect_poll "the automations' page is shown" '"vgs.automations"' settings_page
    page_details
    expect_poll "the automations' status rows are reported" True page_reported vgs.automations
    # The Status section's heading at the top.
    if section="$(settings_section Status SectionHeader Status)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - margin))" || fail "the scroll to the automations' status failed"
    else
      fail "the automations' Status section is unreadable: $section"
    fi
    park_pointer
    take "settings-$1-automations"
    if [[ $auto_found == False ]]; then
      expect "disabling vgs.automations is allowed" ok ipc shell setPluginEnabled vgs.automations false
      expect_poll "vgs.automations is gone" False record_exists vgs.automations
    fi
    automations_stand_ins_restore "$sandbox/shots-automations-$1"
  fi
  # The Jarvis page at its top, the daemon's status reported: the plugin
  # enabled over the J09 world the harness prepares for every sandbox, as
  # rows/jarvis.sh enables it, so the child reaches no audio, account,
  # network or desktop; disabled again after the shot.
  if "$has_jarvis"; then
    expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
    expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
    # Jarvis requires wlrctl, which the shell finds absent, so enabling it
    # raises its requirement notice, which closes before the shot.
    for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
    close_notices
    expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
    expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
    page_details
    expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
    settings_scroll_to 0 >/dev/null || fail "the Jarvis page did not scroll to the top"
    expect_poll "the Jarvis page is at its top" True settings_at_top
    park_pointer
    take "settings-$1-jarvis"
    expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
    expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  fi
  # The Scratchpads page at its Pads section, opened as a click opens it so
  # no focus ring or tooltip covers it, one pad of the item defaults
  # written through the window, so the shot shows the list field; the pad
  # starts no app, since it is never pressed. The pads and the enablement
  # are put back after the shot.
  local pads_found=unread
  if "$has_scratchpads"; then
    pads_found="$(plugin_enabled vgs.scratchpads)" || pads_found=unread
    [[ $pads_found == True || $pads_found == False ]] || fail "vgs.scratchpads' enablement is unreadable: $pads_found"
  fi
  if [[ $pads_found != unread ]]; then
    if [[ $pads_found == False ]]; then
      expect "enabling vgs.scratchpads is allowed" ok ipc shell setPluginEnabled vgs.scratchpads true
      expect_poll "vgs.scratchpads is built" True record_exists vgs.scratchpads
    fi
    expect "the window opens the Scratchpads page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.scratchpads
    expect_poll "the Scratchpads page is shown" '"vgs.scratchpads"' settings_page
    expect "the Pads field's Add is clicked" clicked ipc smoke invokeInstance "$settings_kind" vgs.settings listAdd '{"id":"vgs.scratchpads","key":"pads"}'
    # The section's heading three margins under the top, clear of the
    # header, with the Add button its last line.
    if section="$(settings_section Pads RowAction Add)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - 3 * margin))" || fail "the scroll to the Pads section failed"
    else
      fail "the Pads section is unreadable: $section"
    fi
    park_pointer
    expect "the Settings window's root takes the focus" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    take "settings-$1-scratchpads"
    expect "the pad is removed after the shot" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.scratchpads","key":"pads","value":[]}'
    if [[ $pads_found == False ]]; then
      expect "disabling vgs.scratchpads is allowed" ok ipc shell setPluginEnabled vgs.scratchpads false
      expect_poll "vgs.scratchpads is gone" False record_exists vgs.scratchpads
    fi
  fi
  # The Web Apps page at its Web apps section, opened as a click opens it,
  # one web app written through the window. Its address is the loopback
  # discard port, where nothing listens, so the service's read of the site
  # reaches no network and fails at once; the shot shows the list field.
  # Each host browser entry hides behind a shadow while Web Apps runs,
  # though the scene opens no web app.
  # The web apps, their entry, the shadows and the enablement are put back
  # after the shot.
  local webapps_found=unread
  if "$has_webapps"; then
    webapps_found="$(plugin_enabled vgs.webapps)" || webapps_found=unread
    [[ $webapps_found == True || $webapps_found == False ]] || fail "vgs.webapps' enablement is unreadable: $webapps_found"
  fi
  if [[ $webapps_found != unread ]] && ! webapps_shadows_plant; then
    fail "the host browser entries could not be shadowed, so Web Apps is not started"
    webapps_shadows_remove
    webapps_found=unread
  fi
  if [[ $webapps_found != unread ]]; then
    if [[ $webapps_found == False ]]; then
      expect "enabling vgs.webapps is allowed" ok ipc shell setPluginEnabled vgs.webapps true
      expect_poll "vgs.webapps is built" True record_exists vgs.webapps
    fi
    expect "the window opens the Web Apps page as a click does" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPluginByPointer vgs.webapps
    expect_poll "the Web Apps page is shown" '"vgs.webapps"' settings_page
    expect "the Web apps field's Add is clicked" clicked ipc smoke invokeInstance "$settings_kind" vgs.settings listAdd '{"id":"vgs.webapps","key":"apps"}'
    expect "the web app's address and name are written" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.webapps","key":"apps","value":[{"name":"1","url":"http://127.0.0.1:9/","title":"Mail","icon":""}]}'
    if section="$(settings_section "Web apps" RowAction Add)"; then
      read -r start _ _ <<<"$section"
      settings_scroll_to "$((start - 3 * margin))" || fail "the scroll to the Web apps section failed"
    else
      fail "the Web apps section is unreadable: $section"
    fi
    park_pointer
    expect "the Settings window's root takes the focus" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
    expect "no notice covers the Web Apps page" null notice_shown
    take "settings-$1-webapps"
    expect "the web app is removed after the shot" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.webapps","key":"apps","value":[]}'
    expect_poll "the removed web app's entry is gone" absent bash -c '[[ -e $1 ]] && echo present || echo absent' _ "$home/.local/share/applications/vgs-webapp-1.desktop"
    if [[ $webapps_found == False ]]; then
      expect "disabling vgs.webapps is allowed" ok ipc shell setPluginEnabled vgs.webapps false
      expect_poll "vgs.webapps is gone" False record_exists vgs.webapps
    fi
    webapps_shadows_remove
  fi
  expect "the window opens the launcher's page again" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.launcher
  expect_poll "the launcher's page is shown again" '"vgs.launcher"' settings_page
  click_in "$settings_surface" "$settings_kind" vgs.settings TitleButton Launcher || fail "the click on the title failed"
  expect_poll "the title's menu opens" True settings_menu_open
  # The menu opens under the title; the pointer rests on its first entry,
  # 20 px under the title, which highlights it and shows the scroll bar.
  if title="$(ipc smoke windowGeometry "$settings_kind" vgs.settings TitleButton Launcher)" && [[ $title == \[* ]]; then
    read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); print(json.dumps([r[0], r[1] + r[3], 80, 40]))' "$title")")
    hover "$((x - 6))" "$y" && hover "$x" "$y" || fail "the hover inside the title's menu failed"
    expect_poll "the title's menu reports the pointer inside it" True settings_menu_hovered
    expect_poll "the pointer takes the menu's highlight" True settings_menu_pointed
  fi
  take_posed "settings-$1-menu"
  # The same menu, the pointer off it, scrolled so the highlighted entry is
  # half past the list's top edge: its fill cut there, inside a rounded
  # corner's curve. The pointer leaving the entries clears a highlight no
  # key chose (Menu.qml), so Down highlights the first entry first.
  park_pointer
  type_keys -k Down || fail "sending Down to the title's menu failed"
  expect_poll "Down highlights an entry of the title's menu" True settings_menu_highlighted
  if half="$(ipc smoke themeValue menu.item.height)" && [[ $half =~ ^[0-9]+$ ]]; then
    expect "the title's menu scrolls its highlight half past the top" "$((half / 2))" ipc smoke scrollMenu "$settings_kind" vgs.settings "$((half / 2))"
    take_posed "settings-$1-menu-scrolled"
  else
    fail "the title's menu entry height is unreadable: ${half:-}"
  fi
  type_keys -k Escape || fail "sending Escape to the title's menu failed"
  expect_poll "the title's menu closes" False settings_menu_open
  expect "the window opens the Bar plugin page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.bar
  expect_poll "the Bar plugin page is shown" '"vgs.bar"' settings_page
  take "settings-$1-bar-page"
  park_pointer
  expect "the window opens the notifications' page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.notifications
  expect_poll "the notifications' page is shown" '"vgs.notifications"' settings_page
  page_keys
  expect_poll "the notifications' status rows are reported" True page_reported vgs.notifications
  # The Slack tokens' section in view: its heading at the top, and, when the
  # section is taller than the area, a second shot with its last line at
  # the bottom, so every line and command shows across the two.
  if section="$(slack_section)"; then
    read -r start end height <<<"$section"
    settings_scroll_to "$((start - margin))" || fail "the scroll to the Slack section failed"
    park_pointer
    take "settings-$1-slack"
    if (( end - start + 2 * margin > height )); then
      settings_scroll_to "$((end + margin - height))" || fail "the scroll to the Slack section's end failed"
      park_pointer
      take "settings-$1-slack-end"
    fi
  else
    fail "the notifications' Slack section is unreadable: $section"
  fi
  if "$has_setup_steps"; then scene_setup_steps "$1"; fi
  settings_close
  # The monitor made narrower than the window (narrow_begin): the gear
  # opens the window on its bar's monitor, the list first and then a page.
  narrow_begin
  expect "the gear opens the window on the narrow monitor" ok ipc smoke invokeInstance "$(bar_key)" vgs.settings toggle ''
  expect_poll "the narrow window maps" 1 settings_count
  expect "the narrow Settings window's root takes the focus" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "settings-$1-narrow-list"
  expect "the narrow window opens the probe's page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
  expect_poll "the probe's page is shown on the narrow monitor" '"acme.probe"' settings_page
  take "settings-$1-narrow-page"
  settings_close
  narrow_end
}


plugin_pages_list() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | python3 -c 'import json,sys; print("\n".join(p["id"] for p in json.load(sys.stdin)))'
}

# Record the manager's state, not credentials. Stored secrets never enter
# manager rows; this is the same state the page uses to draw its fields.
page_state_record() { # IMAGE MODE ID
  local state theme
  theme="$(ipc smoke themeName)" || { fail "the $3 page theme is unreadable"; return 1; }
  capture_theme_check "$2" "$theme" || return 1
  state="$(ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
rows=json.load(sys.stdin)
row=next((r for r in rows if r.get("id")==sys.argv[1]),None) if isinstance(rows,list) else None
keys=("enabled","kinds","settings","settingChoices","status","requirements","errors")
print("absent" if row is None or not all(k in row for k in keys) else json.dumps({k:row[k] for k in keys},sort_keys=True,separators=(",",":")))' "$3")" || { fail "the $3 page state is unreadable"; return 1; }
  [[ $state == \{* ]] || { fail "the $3 page state is $state"; return 1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$capture_source" "$theme" "$3" "$state" >>"$SHOT_DIR/page-states.tsv"
}

# plugin_page_shots MODE ID [NAME [TAB]]: every screen of plugin ID's page.
# A requested Setup tab that is absent leaves Settings visible, so the
# captured strip proves that the plugin has no Setup tab.
plugin_page_shots() {
  local id="$2" name="${3:-plugin-pages-$1-$2}" requested="${4:-settings}" shown=Settings tabs image suffix=1 at cy ch h y=0
  expect "the window opens the $id page for screenshots" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$id"
  expect_poll "the $id page is shown for screenshots" "\"$id\"" settings_page
  case "$requested" in
    setup)
      tabs="$(ipc smoke itemValues "$settings_kind" vgs.settings TabPages model | py_reply 'import json,sys; rows=json.load(sys.stdin); print("unreadable" if len(rows)!=1 or not isinstance(rows[0].get("model"),list) else "setup" if "Setup" in rows[0]["model"] else "absent")')" || { fail "the $id tab strip is unreadable"; return; }
      [[ $tabs != unreadable ]] || { fail "the $id tab strip is unreadable"; return; }
      if [[ $tabs == setup ]]; then settings_setup; shown=Setup; fi ;;
    details) page_details; shown=Details ;;
    settings) ;;
    *) fail "the requested tab is unknown: $requested"; return ;;
  esac
  if [[ $shown == Settings ]]; then
    settings_tab_click Settings || { fail "the click on the $id Settings tab failed"; return; }
    expect_poll "the $id Settings tab is shown for screenshots" Settings settings_tab_text
  fi
  at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" || at=""
  if [[ $at != "["* ]]; then
    fail "the $id page did not scroll to its top: ${at:-no reply}"
    return
  fi
  while :; do
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    image="$name"
    (( suffix == 1 )) || image="$name-$suffix"
    take "$image"
    page_state_record "$image" "$1" "$id"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$image" "$1" "$capture_source" "$id" "$requested" "$shown" "$cy" >>"$SHOT_DIR/pages.tsv"
    (( cy + h < ch )) || break
    y=$(( cy + h - 40 ))
    suffix=$(( suffix + 1 ))
    at="$(ipc smoke scrollTo "$settings_kind" vgs.settings "$y")" || at=""
    if [[ $at != "["* ]]; then
      fail "the $id page did not scroll to page $suffix: ${at:-no reply}"
      break
    fi
  done
}

# Each state uses the device fixture's systemctl and CUPS world. The
# Settings setup's permissive systemctl is restored before another page.
plugin_printers_shots() { # MODE REQUESTED_TAB_SUFFIX
  local mode="$1" tab="${2#:}" shot_tab state enabled copy="$home/.config/vgshell/plugins/vgs.printers"
  [[ -n $tab ]] || tab=settings
  devices_ready printers-page-shot || return
  devices_system_tree >/dev/null || { fail "the Printers page system tree is unreadable"; return; }
  enabled="$(plugin_enabled vgs.printers)" || return
  [[ $enabled == True || $enabled == False ]] || { fail "the Printers page enablement is unreadable"; return; }
  cp -- "$shim/systemctl" "$sandbox/shots-printers-systemctl"
  cp -- "$sandbox/shots-device-systemctl" "$shim/systemctl"
  for state in ready missing off masked; do
    expect "Printers stops before $state" ok ipc shell setPluginEnabled vgs.printers false
    expect_poll "Printers service is gone before $state" False record_exists vgs.printers
    if [[ $state == missing ]]; then
      expect "the missing-CUPS page fixture is written" copy=written cups_uninstalled_copy "$copy"
    elif [[ -d $copy ]]; then
      rm -rf -- "${copy:?}"
    fi
    case $state in
      ready|missing)
        device_reply systemctl 0 "" is-active --quiet cups.service
        expect "the Printers page scheduler runs for $state" world=set cups_world '{"down": false}' ;;
      off|masked)
        device_reply systemctl 3 "" is-active --quiet cups.service
        device_reply systemctl 3 "" is-active --quiet cups.socket
        if [[ $state == masked ]]; then
          device_reply systemctl 0 masked show --property=LoadState --value cups.service
        else
          device_reply systemctl 0 loaded show --property=LoadState --value cups.service
        fi
        expect "the Printers page scheduler is down for $state" world=set cups_world '{"down": true}' ;;
    esac
    tree_rescan "the Printers $state page fixture is scanned"
    expect "Printers enables for its $state page" ok ipc shell setPluginEnabled vgs.printers true
    expect_poll "Printers service builds for its $state page" True record_exists vgs.printers
    expect "Settings opens Printers for its $state reading" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.printers
    case $state in
      ready) expect_poll "Printers reads its running scheduler" '"read"' printers_cups ;;
      missing) expect_poll "Printers reads its missing CUPS" '"missing"' printers_cups ;;
      off|masked) expect_poll "Printers reads its stopped scheduler" '"down"' printers_cups ;;
    esac
    case $state in
      off) expect_poll "the Printers service can be enabled" '"needed"' ipc smoke readInstance service vgs.printers step ;;
      masked) expect_poll "the Printers service is masked" '"denied"' ipc smoke readInstance service vgs.printers step ;;
    esac
    expect_poll "the Printers $state printing row is reported" reported plugin_printers_report
    close_notices
    shot_tab="$tab"
    [[ $state == ready ]] || shot_tab=setup
    plugin_page_shots "$mode" vgs.printers "plugin-pages-$mode-vgs.printers-$shot_tab-$state" "$shot_tab"
  done
  expect "Printers stops after its page states" ok ipc shell setPluginEnabled vgs.printers false
  expect_poll "Printers service is gone after its page states" False record_exists vgs.printers
  expect "the Printers page scheduler runs again" world=set cups_world '{"down": false}'
  device_reply_clear systemctl
  cp -- "$sandbox/shots-printers-systemctl" "$shim/systemctl"
  tree_rescan "the Printers page fixtures are removed"
  if [[ $enabled == True ]]; then
    expect "Printers enables as its page found it" ok ipc shell setPluginEnabled vgs.printers true
  fi
}
plugin_printers_report() { status_row vgs.printers printing | py_reply 'import json,sys; row=json.load(sys.stdin); print(row["report"])'; }

scene_plugin-pages() { # MODE
  local id ids=()
  expect "the Settings window opens for all plugin pages" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for all plugin pages" 1 settings_count
  if [[ ${#page_ids[@]} -gt 0 ]]; then
    ids=("${page_ids[@]}")
  else
    mapfile -t ids < <(plugin_pages_list)
  fi
  if [[ ${#ids[@]} -eq 0 ]]; then
    fail "the Settings window listed no plugins for plugin page screenshots"
  fi
  for id in "${ids[@]}"; do
    if [[ ${id%:*} == vgs.printers ]]; then
      plugin_printers_shots "$1" "${id#vgs.printers}"; continue
    fi
    case "$id" in
      *:settings|*:setup|*:details) plugin_page_shots "$1" "${id%:*}" "plugin-pages-$1-${id%:*}-${id##*:}" "${id##*:}" ;;
      *) plugin_page_shots "$1" "$id" ;;
    esac
  done
  settings_close
}


info_entry() { # ID KEY
  python3 - "$tree/shell/plugins/$1/manifest.json" "$2" <<'PYINFO'
import json, sys
manifest = json.load(open(sys.argv[1]))
key = sys.argv[2]
for section in ("schema", "status"):
    entry = manifest.get(section, {}).get(key, {})
    if "info" not in entry:
        continue
    print("\t".join((section, entry["label"], entry["info"])))
    break
else:
    sys.exit("sandbox-shots: refused: info=%s reason=info-missing" % key)
PYINFO
}
info_close_click() {
  local rect x y
  rect="$(ipc smoke popupItemGeometry window vgs.settings Dialog "$1" Button Close)" || return 1
  [[ $rect == \[* ]] || { echo "info_close_click: no Close button in dialog $1: $rect" >&2; return 1; }
  read -r x y < <(at_centre vgs:dialog "$rect") || return 1
  click "$x" "$y"
}
scene_info-dialog() { # MODE
  local pair id key section tab scope label text entry
  expect "Settings opens for info dialogs" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for info dialogs" 1 settings_count
  for pair in "${info_entries[@]}"; do
    id="${pair%:*}" key="${pair##*:}"
    entry="$(info_entry "$id" "$key")" || { fail "the $pair info entry is unreadable"; continue; }
    IFS=$'\t' read -r section label text <<<"$entry"
    expect "Settings opens $pair" ok ipc shell summon "$settings_kind" vgs.settings "{\"plugin\":\"$id\"}"
    expect_poll "Settings shows $pair" "\"$id\"" settings_page
    if [[ $pair == vgs.updates:rebootNotice ]]; then
      shots_baseline_safety expect "the reboot notice Info fixture is unanswered" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
      shots_baseline_safety expect "the choice panel hides before its Info popup" ok ipc shell hide panel vgs.updates
    fi
    scope=SettingField
    if [[ $section == status ]]; then
      page_status "$id" "$key"
      scope=Field
    fi
    tab="$(settings_tab_text)" || { fail "the $pair tab is unreadable"; continue; }
    expect_poll "Settings shows $pair on $tab" "\"$id/$tab\"" ipc smoke readInstance "$settings_kind" vgs.settings shownPage
    settings_press --type InfoButton "About $label" "$scope" "$label" || { fail "the click on $pair info failed"; continue; }
    shots_baseline_safety expect_poll "$pair info opens" shown info_link_shown "$text"
    park_pointer
    take "info-$1-$id-$key"
    info_close_click "$label" || fail "the $pair info Close failed"
    expect_poll "$pair info closes" absent info_link_shown "$text"
    [[ -n $click_pane && $1 == light ]] || continue
    settings_press --type InfoButton "About $label" "$scope" "$label" || { fail "the second click on $pair info failed"; continue; }
    expect_poll "$pair info opens for its link" shown info_link_shown "$text"
    info_link_click "$text" || fail "the click on $pair info link failed"
    expect_poll "$pair info link opens its pane" "[\"$click_pane\"]" window_panes
    expect "System hides after the info link" ok ipc shell hide window vgs.system
    expect_poll "the info link leaves no pane" '[]' window_panes
  done
  settings_close
}


# The browsers' readings: the theme view's shown card count, whether it
# names a problem, the card it offers wallpapers for, and the wallpaper
# view's selected card kind.
theme_view_count() { ipc smoke readDescendant overlay vgs.themes ThemeView shownCards | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
theme_view_problem() { ipc smoke readDescendant overlay vgs.themes ThemeView problem | py_reply 'import json,sys; print(json.load(sys.stdin) != "")'; }
theme_view_offer() { ipc smoke readDescendant overlay vgs.themes ThemeView offer | py_reply 'import json,sys; o=json.load(sys.stdin); print(json.dumps(None if o is None else o["name"]))'; }
wallpaper_selected_kind() { ipc smoke readDescendant overlay vgs.themes WallpaperView selected | py_reply 'import json,sys; s=json.load(sys.stdin); print(json.dumps(None if s is None else s["kind"]))'; }
wallpaper_failure_shown() {
  local problem
  problem="$(ipc smoke readDescendant overlay vgs.themes WallpaperView problem)" || return
  ipc smoke descendantGeometry overlay vgs.themes | py_reply 'import json,sys
problem=json.loads(sys.argv[1]); rows=json.load(sys.stdin)
print(isinstance(problem,str) and bool(problem) and isinstance(rows,list) and any(
    r["type"] == "Label" and r.get("text") == problem and r["visible"] and r["box"][2] > 0 and r["box"][3] > 0 for r in rows))' "$problem"
}
# sandbox_vgshell ARGS...: bin/vgshell in the sandbox on the PATH every sandbox
# shell starts with, so the runner meets the commands the shell meets. The
# host's PATH can hold the browser-policy writer the run hides from every
# shell (shell_hidden_commands); the CLI would then judge the chromium
# target the settings scene ships set up and run its reload hook, which
# the theme judge refuses under the test-run marker, failing the apply.
sandbox_vgshell() { "${shell_env[@]}" PATH="$shell_start_path" "$repo/bin/vgshell" "$@"; }
# themes_restore MODE LABEL: vgs applied, which draws Black, then the mode's
# theme, after a scene applied another package.
themes_restore() {
  sandbox_vgshell theme apply vgs >/dev/null || fail "vgs applies after $2"
  expect_poll "Black is drawn after $2" 1 layer_count vgs:background
  set_mode "$1"
}
# browser_card_right: the centre of the card right of the selected one on
# a browser's rail, the selected card being the largest, as `X Y`.
browser_card_right() {
  ipc smoke descendantGeometry overlay vgs.themes | py_reply 'import json,sys
cards = [r["box"] for r in json.load(sys.stdin) if r["type"] == "AngledCard" and r["box"][2] > 0 and r["box"][3] > 0]
selected = max(cards, key=lambda b: b[2] * b[3]) if cards else None
right = [b for b in cards if selected is not None and b[0] > selected[0]]
b = min(right, key=lambda b: b[0]) if right else None
print("none" if b is None else "%d %d" % (b[0] + b[2] / 2, b[1] + b[3] / 2))'
}
# theme_browser_box: the box around the theme browser's tabs, its selected
# card, the largest, and the name the filter shows under it, as
# `[x, y, w, h]`, or `none`.
theme_browser_box() {
  ipc smoke descendantGeometry overlay vgs.themes | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r["visible"] and r["box"][2] > 0 and r["box"][3] > 0]
tabs = [r["box"] for r in rows if r["type"] == "Tabs"]
cards = [r["box"] for r in rows if r["type"] == "AngledCard"]
names = [r["box"] for r in rows if r["type"] == "Label" and r.get("role") == "h3" and r.get("text") == sys.argv[1]]
boxes = [tabs[0], max(cards, key=lambda b: b[2] * b[3]), names[0]] if tabs and cards and names else []
left, top = (min(b[0] for b in boxes), min(b[1] for b in boxes)) if boxes else (0, 0)
print(json.dumps([left, top, max(b[0] + b[2] for b in boxes) - left, max(b[1] + b[3] for b in boxes) - top]) if boxes else "none")' "$theme_card"
}
rail_card_hovered() { ipc smoke itemValues overlay vgs.themes AngledCard hovered | py_reply 'import json,sys; print(any(v["hovered"] is True for v in json.load(sys.stdin)))'; }
# hover_card LABEL: the pointer on that card, held until a card reports it
# twice in a row. A tree whose cards draw no hover takes the shot once the
# pointer is there.
hover_card() {
  local at x y i held=0
  at="$(browser_card_right)" && [[ $at != none ]] || { fail "$1: no card right of the selected one"; return 1; }
  read -r x y <<<"$at"
  if ! "$card_hover_state"; then
    hover "$x" "$y" || { fail "$1: the hover failed"; return 1; }
    ok "$1 (the tree's cards draw no hover)"; return 0
  fi
  for i in $(seq 1 50); do
    hover "$((x + i % 2))" "$y" || { fail "$1: the hover failed"; return 1; }
    if [[ $(rail_card_hovered) == True ]]; then held=$((held + 1)); else held=0; fi
    if (( held >= 2 )); then ok "$1"; return 0; fi
    sleep 0.1
  done
  fail "$1: no card reported the pointer"
  return 1
}

# The same required Token step before and after completion. The fixture's
# publisher changes its status; the page's shared judge chooses the warning.
setup_tab_ready=false
setup_tab_prepare() {
  local fixture
  "$setup_tab_ready" && return 0
  setup_tab_ready=true
  for fixture in acme.probe acme.bare acme.needs acme.status; do
    mkdir -p "$home/.config/vgshell/plugins/$fixture"
    cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
  done
  tree_rescan "the setup tab fixtures are scanned"
  for fixture in acme.probe acme.bare acme.needs acme.status; do
    expect "enabling $fixture for the setup tab shots is allowed" ok ipc shell setPluginEnabled "$fixture" true
  done
  expect_poll "the status fixture is built for setup warning shots" True record_exists acme.status
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
}
setup_tab_mark() { ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$list_row" "$1" "$2" "$3" | py_reply 'import sys; print("absent" if sys.stdin.read().strip() == "absent" else "drawn")'; }
setup_tab_marks() { printf '%s %s\n' "$(setup_tab_mark "$1" Badge "Setup needed")" "$(setup_tab_mark "$1" IconButton "Open setup")"; }
setup_tab_tip() { ipc smoke itemValues "$settings_kind" vgs.settings Tooltip opened | py_reply 'import json,sys; print(any(v["opened"] is True for v in json.load(sys.stdin)))'; }
setup_tab_page() { # ID
  expect "the window opens the $1 page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin "$1"
  expect_poll "the $1 page is shown" "\"$1\"" settings_page
}
setup_tab_warning() {
  ipc smoke itemValues "$settings_kind" vgs.settings TabPages warningTabs | py_reply 'import json,sys; rows=json.load(sys.stdin); print("warning" if len(rows)==1 and "Setup" in rows[0].get("warningTabs",[]) else "clear" if len(rows)==1 else "unreadable")'
}
setup_tab_token_tone() { status_row acme.status token | py_reply 'import json,sys; print(json.load(sys.stdin)["tone"])'; }
scene_setup-tab() { # MODE
  local rect x y state token warning optional_icon=false list_marks="drawn absent"
  if tree_has shell/plugins/vgs.settings/ListPage.qml '"Open setup"'; then
    optional_icon=true
    list_marks="drawn drawn"
  fi
  setup_tab_prepare
  expect "the fixture publishes a complete check" ok ipc acme.status invoke set 'check={"tone":"ok","text":"The check is complete"}'
  expect "the fixture publishes a missing token" ok ipc acme.status invoke set 'token="absent"'
  expect "the Settings window opens for the setup tab shots" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the setup tab shots" 1 settings_count
  expect_poll "the Acme Sync row draws its required badge and the captured tree's optional-icon state" "$list_marks" setup_tab_marks "Acme Sync"
  expect "the Probe row draws neither mark" "absent absent" setup_tab_marks Probe
  expect "the Settings window's root takes the focus for the list image" focused ipc smoke invokeInstance "$settings_kind" vgs.settings focusInstance ""
  take "setup-tab-$1-list"
  if "$optional_icon"; then
    rect="$(ipc smoke scopedWindowGeometry "$settings_kind" vgs.settings "$list_row" 'Acme Sync' IconButton 'Open setup')" || rect=""
    if [[ $rect == \[* ]] && read -r x y < <(at_centre "$settings_surface" "$rect") && hover "$((x - 6))" "$y" && hover "$x" "$y"; then
      expect_poll "the optional-tool icon's tooltip opens" True setup_tab_tip
      take_posed "setup-tab-$1-list-tooltip"
    else
      fail "the Acme Sync row's optional-tool icon has no box: $rect"
    fi
  fi
  park_pointer
  setup_tab_page acme.probe
  take "setup-tab-$1-no-setup"
  for state in incomplete complete; do
    token=absent warning=warning
    [[ $state != complete ]] || { token=present; warning=clear; }
    expect "the fixture publishes its $state Token step" ok ipc acme.status invoke set "token=\"$token\""
    setup_tab_page acme.status
    settings_setup
    if [[ $state == incomplete ]]; then
      expect_poll "the fixture's Token is missing" warning setup_tab_token_tone
    else
      expect_poll "the fixture's Token is present" success setup_tab_token_tone
    fi
    if tree_has shell/Ui/layout/TabPages.qml warningTabs; then
      expect_poll "the Setup tab warning follows the $state required step" "$warning" setup_tab_warning
    else
      warning=unsupported
    fi
    settings_scroll_to 0 || fail "the fixture Setup tab did not scroll to its top"
    park_pointer
    take "setup-tab-$1-fixture-$state"
    printf '%s\t%s\t%s\t%s\t%s\n' "setup-tab-$1-fixture-$state" "$1" "$capture_source" "$state" "$warning" >>"$SHOT_DIR/setup-states.tsv"
    [[ $state != incomplete ]] || link_hover_shot "setup-tab-$1-fixture-$state-hover" "Set up token"
  done
  settings_close
}

# The Updates page with every tool it requires found: its tab strip holds
# Settings and Details alone. Each
# requirement command the shell does not find, optional ones included,
# since any tool not present gives the page its Setup tab, is stood in by
# a stand-in no step runs: the service reads the planted snapshot
# (updates_snapshot_plant), so it starts no check, and it only looks the
# review agents up on the PATH. The smoke set starts Updates turned off
# with no snapshot, and turning it on then would start a check.
updates_requirement_standins=()
updates_tabs() { ipc smoke itemValues "$settings_kind" vgs.settings TabPages model | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v[0]["model"]) if len(v) == 1 else "tabs=%d" % len(v))'; }
scene_reboot-notice() { # MODE
  shots_baseline_safety expect "Settings opens for the reboot notice" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.updates"}'
  shots_baseline_safety expect "the reboot notice fixture is unanswered" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.updates","key":"rebootNoticeAnswered","value":false}'
  shots_baseline_safety expect "the reboot notice panel opens for capture" ok ipc shell summon panel vgs.updates '{}'
  shots_baseline_safety expect_poll "the unanswered reboot notice opens" '""' ipc smoke readInstance panel vgs.updates problem
  take "reboot-notice-$1"
  record_item "reboot-notice-$1" "$(ipc smoke instanceGeometry panel vgs.updates)"
  settings_close
  expect_poll "the reboot notice closes with Settings" absent ipc smoke readInstance panel vgs.updates problem
}

# The production flyout over status fixtures, with its open-time refresh
# removed only in the disposable capture tree, then the window and the
# terminal plan before an Update that adds the system step. No check or
# update runs.
scene_updates-flyout() { # MODE
  local mode="$1" state values key value
  expect "the Updates provider is held for flyout pictures" held ipc smoke holdStatus service vgs.updates
  expect "Updates opens for its flyout pictures" ok ipc shell summon window vgs.updates '{}'
  expect_poll "the Updates flyout maps" open updates_window
  for state in checking available current failed; do
    values="$(python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" "$state" <<'PYSTATE'
import json, sys, time
snapshot = json.load(open(sys.argv[1]))
state = sys.argv[2]
now = int(time.time() * 1000) - 60000
rows = snapshot["sources"]
for row in rows:
    row.update(label={"pacman":"System", "aur":"AUR", "flatpak":"Flatpak", "mise":"mise", "vgs":"VGS", "plugins":"Plugins", "themes":"Themes"}[row["source"]], checkedAt=now)
    row["packages"] = []
    if state == "current": row["count"] = 0
    if row["source"] == "vgs" and state != "current": row.update(count=0, note={"kind":"aurUpgrade"})
    if state == "failed" and row["source"] == "pacman": row.update(count=None, error="exit=1 connection refused")
values = {"snapshot":{"args":[json.dumps({"checkedAt":now, "error":None, "sources":rows}), True]}, "admission":"online", "checking":state=="checking", "pending":sum(r["count"] or 0 for r in rows), "lastCheck":now,
          "checkState":{"tone":"warning" if state=="failed" else "ok", "text":"System failed" if state=="failed" else "Up to date"}}
for key, value in values.items(): print(key + "\t" + json.dumps(value, separators=(",",":")))
PYSTATE
)" || { fail "the flyout status fixture is unreadable"; return; }
    while IFS=$'\t' read -r key value; do
      if [[ $key == snapshot ]]; then
        # invokeInstanceArgs wraps the argument list in an object: qs IPC
        # strips the brackets of an argument that opens with `[`, as its
        # Probe.qml header records. The production snapshot judge owns rows.
        expect "the $state flyout fixture reads its snapshot" true ipc smoke invokeInstanceArgs service vgs.updates acceptText "$value"
      else
        expect "the $state flyout fixture writes $key" ok ipc smoke heldStatusSet "$key" "$value"
      fi
    done <<<"$values"
    expect_poll "the $state flyout draws its sources" open updates_window
    park_pointer
    take "updates-flyout-$mode-$state"
    record_item "updates-flyout-$mode-$state" "$(surface_box window:Updates)"
  done
  updates_system_first_shots "$mode"
  expect "Updates closes after its flyout pictures" ok ipc shell hide window vgs.updates
  updates_plan_shot "$mode"
}

# The window before an Update that adds the system step: 123 system
# updates, one AUR package the system step joins and the VGS row's
# aurUpgrade note, then the same rows under a failed run's last-run
# banner. The banner's outcome has the shape the captured tree's pipeline
# writes for a failed shell restart: a title apart from its sentence where
# the pipeline stores one, else the one sentence the older pipeline wrote.
updates_system_first_shots() { # MODE
  local mode="$1" titled=false state values key value
  ! tree_has shell/plugins/vgs.updates/tui/pipeline.sh 'version: 1, ended, title' || titled=true
  for state in available banner; do
    values="$(python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" "$state" "$titled" <<'PYSYSTEMFIRST'
import json, sys, time
snapshot = json.load(open(sys.argv[1]))
state, titled = sys.argv[2], sys.argv[3] == "true"
now = int(time.time() * 1000) - 60000
rows = snapshot["sources"]
for row in rows:
    row.update(label={"pacman":"System", "aur":"AUR", "flatpak":"Flatpak", "mise":"mise", "vgs":"VGS", "plugins":"Plugins", "themes":"Themes"}[row["source"]], checkedAt=now, error=None, packages=[])
    if row["source"] == "pacman": row["count"] = 123
    elif row["source"] == "aur": row.update(count=1, packages=[{"name":"sample-package", "old":"1.0", "new":"2.0"}])
    elif row["source"] == "vgs": row.update(count=0, note={"kind":"aurUpgrade"}, packages=[{"name":"vgshell-git", "old":"0.1.0", "new":"0.2.0"}])
    else: row["count"] = 0
outcome = ({"version":1, "ended":"failed", "title":"VGS could not restart", "text":"Restart the computer when you are ready.", "remedy":"computer-restart", "endedAt":now}
           if titled else {"ended":"failed", "text":"VGS could not restart. Restart the computer when you are ready."})
values = {"snapshot":{"args":[json.dumps({"checkedAt":now, "error":None, "sources":rows}), True]}, "admission":"online", "checking":False,
          "pending":sum(r["count"] or 0 for r in rows), "lastCheck":now, "checkState":{"tone":"ok", "text":"Updates available"},
          "lastRun":outcome if state == "banner" else None}
for key, value in values.items(): print(key + "\t" + json.dumps(value, separators=(",",":")))
PYSYSTEMFIRST
)" || { fail "the system-first status fixture is unreadable"; return; }
    while IFS=$'\t' read -r key value; do
      if [[ $key == snapshot ]]; then
        expect "the $state system-first fixture reads its snapshot" true ipc smoke invokeInstanceArgs service vgs.updates acceptText "$value"
      else
        expect "the $state system-first fixture writes $key" ok ipc smoke heldStatusSet "$key" "$value"
      fi
    done <<<"$values"
    expect_poll "the $state system-first window draws its sources" open updates_window
    park_pointer
    take "updates-$mode-$state"
    record_item "updates-$mode-$state" "$(surface_box window:Updates)"
  done
  expect "the system-first pictures clear the last run" ok ipc smoke heldStatusSet lastRun null
}

# The terminal's plan for an Update of VGS alone that adds the system
# step, stopped at the pipeline's own start question. The captured tree's
# tui/update-source.sh runs over a tree whose bin/vgshell answers the
# plan's reads: pacman with paru, 123 system updates, vgshell-git to
# rebuild and snapshots off. Its other files link the captured tree.
updates_plan_shot() { # MODE
  local mode="$1" world="$sandbox/updates-plan-$1" tool
  terminal_world_style "$world" || { fail "the Updates plan terminal colours could not be rendered"; return; }
  mkdir -p -- "$world/tree/bin" "$world/runs" && mkdir -m 700 -- "$world/rt" &&
    ln -s -- "$repo/shell" "$world/tree/shell" && ln -s -- "$repo/bin/lib" "$world/tree/bin/lib" ||
    { fail "the Updates plan tree is not made"; return; }
  cat >"$world/tree/bin/vgshell" <<'PLANVGSHELL'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "pkg review-run") mktemp -d "$PLAN_RUNS/run.XXXXXX" ;;
  "plugin settings") printf '%s\n' '{"intervalHours":6,"hideWhenCurrent":false,"aurCommand":"","snapshot":"off","trustPluginUpdates":false,"placement":"center"}' ;;
  "pkg detect") printf '%s\n' '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"}],"sources":[]}' ;;
  "self status") printf '%s\n' '{"version":"0.1.0","method":"package","package":"vgshell-git","current":"0.1.0.r1.gabc1234","latest":"0.1.0.r2.gdef5678","behind":true,"step":"rebuild","reason":null,"error":null}' ;;
  "pkg plan") [[ ${4:-} == pacman ]] && printf '%s\n' '{"manager":"pacman","binary":"pacman","action":"upgrade","elevate":true,"steps":[["pacman","-Syu"]],"elevator":{"ok":true,"command":"sudo"}}' ;;
  "pkg check") [[ ${5:-} == pacman ]] && printf '%s\n' '[{"source":"pacman","count":123,"packages":[],"checkedAt":"x","error":null}]' ;;
  *) printf 'vgshell: refused: fixture=unanswered args=%s\n' "$*" >&2; exit 70 ;;
esac
PLANVGSHELL
  chmod 755 "$world/tree/bin/vgshell" || { fail "the Updates plan vgshell is not made"; return; }
  # Nothing before the question elevates or touches a package manager; a
  # pipeline that did would meet these, never the host's.
  for tool in sudo doas run0 pacman paru yay; do
    printf '#!/bin/sh\nexit 1\n' >"$world/bin/$tool" && chmod 755 "$world/bin/$tool" || { fail "the $tool stand-in is not written"; return; }
  done
  terminal_world_gum "$world" confirm || return
  terminal_shot "$world" "updates-$mode-plan" org.vgs.tui 'Update VGS' \
    env XDG_RUNTIME_DIR="$world/rt" PLAN_RUNS="$world/runs" VGS_TUI_LIB="$world/tree/bin/lib/tui.sh" VGS_PLUGIN_ID=vgs.updates \
    "$BASH" "$repo/shell/plugins/vgs.updates/tui/update-source.sh" vgs || return
}

scene_updates() { # MODE
  local command commands at
  updates_requirement_standins=()
  commands="$(python3 -c 'import json,sys; print("\n".join(r["command"] for r in json.load(open(sys.argv[1]))["requirements"] if "command" in r))' "$repo/shell/plugins/vgs.updates/manifest.json")" ||
    fail "the Updates requirements are unreadable"
  while IFS= read -r command; do
    [[ -n $command && $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || fail "the $command stand-in is not written"
    updates_requirement_standins+=("$command")
  done <<<"$commands"
  updates_snapshot_plant
  tree_rescan "the Updates requirement stand-ins are scanned"
  expect "enabling vgs.updates for its page shots is allowed" ok ipc shell setPluginEnabled vgs.updates true
  expect_poll "the updates service reads the planted snapshot" 6 updates_pending
  expect "the updates service runs no check" False updates_checking
  close_notices
  expect "the Settings window opens for the Updates page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Updates page" 1 settings_count
  setup_tab_page vgs.updates
  park_pointer
  expect_poll "the Updates page draws no Setup tab before its Settings shot" '["Settings", "Details"]' updates_tabs
  take "updates-$1-settings"
  page_details
  at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" || at=""
  [[ $at == "["* ]] || fail "the Updates Details tab did not scroll to its top: ${at:-no reply}"
  park_pointer
  expect_poll "the Updates page draws no Setup tab before its Details shot" '["Settings", "Details"]' updates_tabs
  take "updates-$1-details"
  settings_close
  expect "the updates service ran no check" False updates_checking
  for command in "${updates_requirement_standins[@]}"; do
    rm -f -- "${shim:?}/$command"
  done
  tree_rescan "the Updates requirement stand-ins are removed"
}

# displays-override, taken only when named: System → Displays after Keep
# saved a rule at scale 2 that a monitor line the user's hyprland.lua loads
# after the layer replaces, holding the output at the mode it read, so the
# pane says the Hyprland file sets the display, with its link.
displays_layer_rule() {
  local status=0
  grep -q -E 'hl\.monitor[[:space:]]*\(' "$home/.local/state/vgshell/hypr/vgs.lua" || status=$?
  case "$status" in 0) echo yes ;; 1) echo no ;; *) return "$status" ;; esac
}
displays_trial() { ipc smoke readInstance service vgs.displays trialState | py_reply 'import json,sys; print(json.load(sys.stdin).get(sys.argv[1], ""))' "$1"; }
scene_displays-override() { # MODE
  local id output held rules
  local -A was=()
  for id in vgs.displays vgs.system; do
    was[$id]="$(plugin_enabled "$id")" || { fail "the override shot cannot read whether $id is enabled"; return; }
    expect "enabling $id for the override shot is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id is built for the override shot" True record_exists "$id"
  done
  output="$(first_name)" && held="$(mode_scale_of "$output")" || { fail "the override shot's output is unreadable"; return; }
  rules="$(python3 - "$output" "$(hidpi_mode_of "$output")" <<'PY'
import json, sys
w, h = map(int, sys.argv[2].split("x"))
print(json.dumps({sys.argv[1]: {"mode": {"width": w, "height": h, "refresh": 60}, "position": {"x": 0, "y": 0}, "scale": 2, "transform": 0}}))
PY
)" || { fail "the override shot's rule is not built"; return; }
  hypr_lua_save displays-override
  monitor_rule "$output" "${held% scale=*}" "${held##*scale=}" >>"$home/.config/hypr/hyprland.lua"
  expect "hyprland.lua loads the override shot's monitor line" ok hypr reload config-only
  expect "the override shot's trial starts" ok ipc smoke invokeInstance service vgs.displays trialRules "$rules"
  expect_poll "the override shot's trial holds" holding displays_trial phase
  expect "Keep saves the override shot's rule" ok ipc smoke invokeInstance service vgs.displays keepTrial "{\"token\":\"$(displays_trial token)\",\"rules\":$rules}"
  expect_poll "the user's line holds $output at $held after Keep" "$held" mode_scale_of "$output"
  expect "System → Displays summons for the override shot" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
  expect_poll "System → Displays is shown for the override shot" '["vgs.displays"]' window_panes
  park_pointer
  take "displays-override-$1"
  expect "the System window hides after the override shot" ok ipc shell hide window vgs.system
  # The layer drops the kept rule before the user's line goes, or the
  # reload would load that rule with no later line to replace it.
  expect "clearing the override shot's rule is allowed" ok ipc smoke invokeInstance service vgs.displays clearRules ""
  expect_poll "the layer drops the override shot's rule" no displays_layer_rule
  hypr_lua_restore displays-override || fail "hyprland.lua is put back after the override shot"
  expect "the nested instance reloads without the override shot's line" ok hypr reload config-only
  expect_poll "$output is back at $held after the override shot" "$held" mode_scale_of "$output"
  for id in vgs.system vgs.displays; do
    [[ ${was[$id]} == True ]] || expect "disabling $id after the override shot is allowed" ok ipc shell setPluginEnabled "$id" false
  done
}

scene_focus() { # MODE
  local start surfaces focus_box
  expect "the gallery summons for focus shots" ok ipc shell summon "$gallery_kind" vgs.gallery '{}'
  expect_poll "the gallery maps for focus shots" 1 surface_count "$gallery_surface"
  expect_poll "the gallery focus examples are complete" '[]' ipc smoke galleryFocusMissing "$gallery_kind" vgs.gallery
  start="$(ipc smoke windowGeometry "$gallery_kind" vgs.gallery SectionHeader Focus)" || start=""
  if [[ $start == \[* ]]; then
    ipc smoke scrollTo "$gallery_kind" vgs.gallery "$(python3 -c 'import json,sys; print(max(0, int(json.loads(sys.argv[1])[1]) - 80))' "$start")" >/dev/null || fail "the gallery did not scroll to the Focus section"
    take_posed "focus-$1-gallery"
  else
    fail "the Gallery Focus section is unreadable: ${start:-}"
  fi
  expect "the gallery hides after focus shots" ok ipc shell hide "$gallery_kind" vgs.gallery
  expect_poll "the gallery focus window is gone" 0 surface_count "$gallery_surface"

  expect "the Settings window opens for focus shots" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings focus window maps" 1 settings_count
  expect_poll "the Settings search holds the keyboard" true ipc smoke activeFocusIn "$settings_kind" vgs.settings
  type_keys -k Tab || fail "sending Tab to Settings for focus shots failed"
  focus_box="$(ipc smoke focused "$settings_kind" vgs.settings)" || focus_box=""
  if [[ $(python3 -c 'import json,sys; row=json.loads(sys.argv[1]); print(len(row) >= 4 and row[3] is True)' "$focus_box" 2>/dev/null || echo False) == True ]]; then
    take_posed "focus-$1-settings-ring"
  else
    fail "the Settings focused control has no focus ring: ${focus_box:-}"
  fi
  type_keys -k Down || fail "moving the Settings list cursor for focus shots failed"
  expect_poll "the Settings list cursor is shown after keys" true ipc smoke readShownDescendant "$settings_kind" vgs.settings ListCursor shown
  take_posed "focus-$1-settings-list-cursor"
  settings_close
}

# The theme previews, one shot a theme, taken only when named: each theme
# applied on the desktop a user sees, the standard bar widgets over the
# stand-ins the bar, panels, AI Usage and Network scenes use, the System
# window on Displays over the device fakes, and Ghostty running the
# owner's tmux and LazyVim (--dotfiles) on this plugin's files with
# Neo-tree open. Each shot is theme-preview-<name>; scripts/theme-previews.sh
# makes each package's preview.jpg from it.
preview_workspaces() { hypr -j workspaces | py_reply 'import json,sys; print(json.dumps(sorted(w["name"] for w in json.load(sys.stdin))))'; }
preview_windows() { hypr -j clients | py_reply 'import json,sys; print(len([c for c in json.load(sys.stdin) if c["mapped"]]))'; }
preview_tmux() { "${shell_env[@]}" PATH="$shell_start_path" tmux "$@"; }
# preview_drawn: whether Neovim has drawn Neo-tree and its status line.
preview_drawn() {
  local pane
  pane="$(preview_tmux capture-pane -p -t vgshell:1)" || return
  [[ $pane == *"~/Projects/vgshell"* && $pane == *NORMAL* ]] && echo True || echo False
}
preview_terminal_pid=""
# preview_terminal_start: tmux with Neovim in its first window and fish in
# its second, then Ghostty on it, so the theme just applied is the one
# Ghostty, tmux and Neovim read as they start.
preview_terminal_start() {
  preview_tmux new-session -d -s vgshell -c "$home/Projects/vgshell" -x 140 -y 42 || { fail "the preview's tmux session did not start"; return; }
  preview_tmux new-window -d -t vgshell -c "$home/Projects/vgshell" || fail "the preview's second tmux window did not open"
  preview_tmux send-keys -t vgshell:1 "nvim ThemeCard.qml -c 'Neotree show'" Enter || fail "Neovim did not start in tmux"
  spawn_display "$sandbox/preview-terminal.log" "${shell_env[@]}" PATH="$shell_start_path" TERM=xterm-256color -- ghostty -e tmux attach -t vgshell || return 1
  preview_terminal_pid="$spawn_pid"
  expect_poll "Neovim draws Neo-tree and its status line" True preview_drawn
}
preview_terminal_stop() {
  [[ -z $preview_terminal_pid ]] || kill -- "-$preview_terminal_pid" 2>/dev/null || true
  preview_terminal_pid=""
  preview_tmux kill-server 2>/dev/null || true
}
# preview_package NAME: NAME's package where apply finds it: vgs ships in
# the tree; a catalog package is laid out as install lays it out, with the
# wallpaper it applies first (scripts/theme-preview-wallpaper.js).
preview_package() {
  local name="$1" dest
  [[ $name == vgs ]] && return 0
  dest="$home/.config/vgshell/themes/$name"
  rm -rf -- "${dest:?}"
  mkdir -p -- "$dest/backgrounds"
  cp -- "$repo/themes/catalog/$name/theme.json" "$dest/theme.json"
  [[ ! -f $repo/themes/catalog/$name/terminal.json ]] || cp -- "$repo/themes/catalog/$name/terminal.json" "$dest/terminal.json"
  [[ ! -d $repo/themes/catalog/$name/targets ]] || cp -R -- "$repo/themes/catalog/$name/targets" "$dest/targets"
  cp -- "${preview_wallpaper[$name]}" "$dest/backgrounds/"
}
scene_theme-previews() { # MODE
  local id name status=0 first_output link target
  # The harness keeps workspace 100 alive for the bar rows' wide pill; a
  # user's desktop has no such workspace. The two windows float at set
  # places, so the wallpaper shows around them, and the pointer is hidden.
  # They go in the configuration, since each theme's apply reloads it.
  hypr_lua_save previews
  sed -i '/workspace = "100", persistent = true/d' "$home/.config/hypr/hyprland.lua"
  cat >>"$home/.config/hypr/hyprland.lua" <<'LUA'
hl.window_rule({ name = "preview-system", match = { title = "^System Settings$" }, float = true, size = { 960, 660 }, move = { 920, 470 } })
hl.window_rule({ name = "preview-terminal", match = { class = "^com\\.mitchellh\\.ghostty$" }, float = true, size = { 1100, 700 }, move = { 60, 80 } })
hl.config({ cursor = { invisible = true } })
LUA
  expect "Hyprland reloads without workspace 100" ok hypr reload
  expect_poll "workspace 100 is gone" '["1", "2"]' preview_workspaces
  devices_up || status=$?
  ((status == 0)) || { fail "the device fakes for the previews did not start: $devices_state"; return; }
  devices_system_tree >/dev/null || { fail "the fakes' system tree for the previews is unreadable"; return; }
  devices_ready network-shot || { fail "the network fakes for the previews are not ready"; return; }
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "the previews have a saved fake profile" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" prepare
  expect "the previews have two wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" wired
  device_reply nmcli 0 $'GENERAL.DEVICE:enp10s0\nGENERAL.TYPE:ethernet\nGENERAL.STATE:100 (connected)\nIP4.ADDRESS[1]:192.0.2.10/24\nIP4.GATEWAY:192.0.2.1' -t device show enp10s0
  for id in vgs.network vgs.bluetooth vgs.sound vgs.displays vgs.system; do
    expect "enabling $id for the previews is allowed" ok ipc shell setPluginEnabled "$id" true
  done
  for id in vgs.launcher vgs.updates vgs.ai-usage vgs.agent-warden vgs.network vgs.bluetooth vgs.sound vgs.settings; do
    expect "$id is placed for the previews" ok ipc shell setPluginPlaced "$id" true
  done
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  for _ in $(seq 1 16); do
    id="$(notice_plugin)" || id=unread
    [[ $id == null ]] && break
    expect_poll "the requirement notice of $id maps" 1 layer_count vgs:notice
    expect_poll "the requirement notice of $id holds the keyboard" true ipc smoke noticeFocused
    type_keys -k Escape || fail "sending Escape to the requirement notice of $id failed"
    expect_poll "Escape closes the requirement notice of $id" closed notice_moved_from "$id"
  done
  expect_poll "no requirement notice is left" null notice_shown
  expect_poll "the displays service lists the three fake displays" 3 displays_listed
  first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || fail "the outputs the displays service reads are unreadable"
  expect "the XDR is on the output" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
  # The owner's tmux and LazyVim, copied, never linked. For the sandbox:
  # panes start fish, not his agent-confine shell; his pane-exit reap hook,
  # which needs his systemd scopes, is dropped; his Neovim reads the
  # sandbox's theme state. His installed plugins and Mason tools are copied,
  # so nothing installs.
  rm -rf -- "${home:?}/.config/tmux" "${home:?}/.config/nvim" "${home:?}/Projects/vgshell"
  mkdir -p -- "$home/.config/ghostty" "$home/.tmux/plugins" "$home/.local/share/nvim" "$home/Projects"
  cp -R -- "$preview_dotfiles/tmux/.config/tmux" "$home/.config/tmux"
  cp -- "$preview_dotfiles/tmux/.tmux.conf" "$home/.tmux.conf"
  sed -i -e '/^set-hook -ga pane-exited .*tmux-scope-reap/d' -e 's|^set -g default-shell .*|set -g default-shell /usr/bin/fish|' "$home/.tmux.conf"
  # Keep the preview's pane title fixed so the status line names no host.
  printf '\nset -g allow-set-title off\n' >>"$home/.tmux.conf"
  cp -R -- "$HOME/.tmux/plugins/tmux-smooth-scroll" "$home/.tmux/plugins/"
  cp -R -- "$preview_dotfiles/nvim/.config/nvim" "$home/.config/nvim"
  printf 'dofile("%s/.local/state/vgshell/theme/neovim.lua")\n' "$home" >"$home/.config/nvim/plugin/vgs-theme.lua"
  cp -R --reflink=auto -- "$HOME/.local/share/nvim/lazy" "$HOME/.local/share/nvim/site" "$HOME/.local/share/nvim/mason" "$home/.local/share/nvim/"
  # A link the copy kept into his data, such as treesitter's queries, names
  # the sandbox's copy instead.
  while IFS= read -r -d '' link; do
    target="$(readlink -- "$link")"
    ln -sfnT -- "$home/.local/share/nvim/${target#"$HOME/.local/share/nvim/"}" "$link"
  done < <(find "$home/.local/share/nvim" -type l -lname "$HOME/.local/share/nvim/*" -print0)
  cp -R -- "$repo/shell/plugins/vgs.themes" "$home/Projects/vgshell"
  # His Ghostty font and padding; the theme's colours come from its target.
  cat >"$home/.config/ghostty/config" <<'GHOSTTY'
font-family = "JetBrainsMono Nerd Font Mono"
font-style = Normal
font-size = 10
adjust-cell-height = 15%
window-padding-x = 10
window-padding-y = 10,0
window-padding-balance = false
window-theme = ghostty
cursor-style = block
cursor-style-blink = false
resize-overlay = never
confirm-close-surface = false
GHOSTTY
  for id in ghostty neovim tmux; do cp -R -- "$fixture_targets/$id" "$repo/themes/targets/$id"; done
  hover "$((mon_w - 2))" "$((mon_h - 2))" || true
  for name in "${preview_themes[@]}"; do
    preview_package "$name"
    sandbox_vgshell theme apply "$name" >/dev/null || true
    expect_poll "the $name theme is published" "$name" ipc smoke themeName
    if [[ $name == vgs ]]; then
      expect_poll "vgs draws Black" 1 layer_count vgs:background
    else
      expect_poll "$name's wallpaper is drawn" 1 layer_count vgs:background
    fi
    preview_terminal_start
    preview_tmux select-pane -t vgshell:1 -T vgshell || fail "the preview's pane title could not be set"
    expect_poll "the terminal is mapped" 1 preview_windows
    # The System window opens last, so it is on top and focused.
    expect "System → Displays summons" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
    expect_poll "System → Displays is shown" '["vgs.displays"]' window_panes
    expect_poll "both windows are mapped" 2 preview_windows
    take_raw "theme-preview-$name"
    expect "the System window hides" ok ipc shell hide window vgs.system
    expect_poll "the System window is gone" hidden system_shown
    preview_terminal_stop
    expect_poll "the terminal is gone" 0 preview_windows
  done
  hypr_lua_restore previews
  expect "Hyprland reloads the harness's configuration" ok hypr reload
}

# theme_edge_frames MODE: frames of the theme browser's rail as it steps
# one card right and then one card left from its eighth card, so a slice
# enters and one leaves at each edge in each direction. The applied
# theme's motion.scale goes to 4, its ceiling, so the rail's glide lasts
# four times its duration, and grim takes the output every 50 ms for 18
# frames from each key: theme-browser-MODE-edge-right-NN.png and
# theme-browser-MODE-edge-left-NN.png. A sequence whose first and last
# frames match caught no step and fails.
theme_edge_frames() { # MODE
  local motion direction i frame frames="$sandbox/edge-frames"
  type_keys -k Home || { fail "Home before the theme browser's edge frames failed"; return 1; }
  for _ in 1 2 3 4 5 6 7; do
    type_keys -k Right || { fail "stepping to the theme browser's edge frame card failed"; return 1; }
  done
  expect_poll "the theme browser rests on its eighth card for the edge frames" 7 ipc smoke readDescendant overlay vgs.themes CardCarousel currentIndex
  motion="$(ipc smoke themeValue motion.scale)" || { fail "the motion scale before the edge frames is unreadable"; return 1; }
  cp -- "$theme_file" "$sandbox/edge-theme.json"
  python3 - "$theme_file" <<'PYEDGE' || { fail "the theme file took no motion scale for the edge frames"; return 1; }
import json, os, sys
path = sys.argv[1]
theme = json.load(open(path))
theme.setdefault("tokens", {}).setdefault("motion", {})["scale"] = 4
with open(path + ".tmp", "w") as out:
    json.dump(theme, out)
os.replace(path + ".tmp", path)
PYEDGE
  expect_poll "the edge frames' rail glides at motion scale 4" 4 ipc smoke themeValue motion.scale
  for direction in right left; do
    rm -rf -- "${frames:?}"
    mkdir -p -- "$frames"
    type_keys -k "${direction^}" || { fail "${direction^} for the theme browser's edge frames failed"; continue; }
    for i in $(seq -w 0 17); do
      shot_grim "$SHOT_SOCKET" "$SHOT_RUNTIME_DIR" -o "$SHOT_OUTPUT" -t ppm "$frames/$i.ppm" 2>>"$sandbox/grim.log" || { fail "edge frame $direction-$i failed"; break; }
      sleep 0.05
    done
    for frame in "$frames"/*.ppm; do
      i="${frame##*/}"
      "$imagemagick" "$frame" "$SHOT_DIR/theme-browser-$1-edge-$direction-${i%.ppm}.png" || fail "edge frame $direction-${i%.ppm} was not converted"
    done
    if cmp -s -- "$frames/00.ppm" "$frames/17.ppm"; then fail "the $direction edge frames caught no step"; else ok "the $direction edge frames show the step"; fi
  done
  cp -- "$sandbox/edge-theme.json" "$theme_file.tmp"
  mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "the theme browser's motion scale returns after the edge frames" "$motion" ipc smoke themeValue motion.scale
}

scene_theme-browser() { # MODE
  local selected
  selected_path() { ipc smoke readDescendant overlay vgs.themes ThemeView selected | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("previewImage") or d.get("image") or "")'; }
  selected_ready() { selected="$(selected_path)" && [[ -n $selected ]] && ipc smoke images overlay vgs.themes | python3 -c 'import json,sys; path=sys.argv[1]; print(any(i[0] == path and i[1] == "ready" for i in json.load(sys.stdin)))' "$selected"; }
  mkdir -p -- "$themes_mismatch"
  printf '%s\n' '{ "schemaVersion": 1, "name": "other", "tokens": {} }' >"$themes_mismatch/theme.json"
  expect "vgs.themes enables for the theme browser shot" ok ipc shell setPluginEnabled vgs.themes true
  expect_poll "vgs.themes is built for the theme browser shot" True record_exists vgs.themes
  expect "the theme browser opens" ok ipc shell summon overlay vgs.themes '{"view":"themes"}'
  expect_poll "the theme browser maps" 1 layer_count vgs:overlay
  expect_poll "the theme browser holds the keyboard" true ipc smoke activeFocusIn overlay vgs.themes
  expect_poll "the theme browser reads its cards" true ipc smoke readDescendant overlay vgs.themes ThemeView loaded
  park_pointer
  take "theme-browser-$1-loaded"
  hover_card "the pointer rests on the theme browser's next card" && take_posed "theme-browser-$1-hover"
  park_pointer
  theme_edge_frames "$1"
  type_keys zzqx || fail "typing the theme browser's empty filter failed"
  expect_poll "the theme browser's filter matches no card" 0 theme_view_count
  take "theme-browser-$1-empty"
  word_hover_shot "theme-browser-$1-empty-hover-action" "Clear filter"
  type_keys -k Escape || fail "clearing the theme browser's filter failed"
  type_keys mismatch || fail "typing the refused package's name failed"
  expect_poll "the theme browser selects the refused package" '"mismatch"' ipc smoke readDescendant overlay vgs.themes ThemeView selectedName
  type_keys -k Return || fail "Enter on the refused package failed"
  expect_poll "the theme browser names the refused package's problem" True theme_view_problem
  take "theme-browser-$1-failure"
  # A new open starts with no filter and no problem line.
  expect "the theme browser hides before the catalog shot" ok ipc shell hide overlay vgs.themes
  expect_poll "the theme browser is gone before the catalog shot" 0 layer_count vgs:overlay
  expect "the theme browser opens for the catalog shot" ok ipc shell summon overlay vgs.themes '{"view":"themes"}'
  expect_poll "the theme browser reads its cards for the catalog shot" true ipc smoke readDescendant overlay vgs.themes ThemeView loaded
  type_keys "$theme_card" || fail "typing the theme-browser card failed"
  expect_poll "the theme browser selects $theme_card" "\"$theme_card\"" ipc smoke readDescendant overlay vgs.themes ThemeView selectedName
  expect_poll "the selected catalog image is ready" True selected_ready
  take "theme-browser-$1-catalog-$theme_card"
  # Enter installs and applies the catalog card, whose wallpapers are not
  # downloaded, so the view offers them; Not now declines, and vgs and
  # the mode's theme are applied again before the installed shot.
  type_keys -k Return || fail "Enter on the catalog theme-browser card failed"
  expect_poll "the theme browser offers $theme_card's wallpapers" "\"$theme_card\"" theme_view_offer
  park_pointer
  take "theme-browser-$1-download"
  click_item overlay vgs.themes Button "Not now" || fail "the click on Not now failed"
  expect_poll "Not now declines the offer" null theme_view_offer
  park_pointer
  expect "the theme browser hides before the installed shot" ok ipc shell hide overlay vgs.themes
  expect_poll "the theme browser is gone before the installed shot" 0 layer_count vgs:overlay
  themes_restore "$1" "the theme browser's install"
  rm -rf -- "${home:?}/.config/vgshell/themes/${theme_card:?}"
  mkdir -p -- "$home/.config/vgshell/themes/$theme_card/backgrounds"
  cp -- "$repo/themes/catalog/$theme_card/theme.json" "$home/.config/vgshell/themes/$theme_card/theme.json"
  [[ ! -f $repo/themes/catalog/$theme_card/terminal.json ]] || cp -- "$repo/themes/catalog/$theme_card/terminal.json" "$home/.config/vgshell/themes/$theme_card/terminal.json"
  "$imagemagick" "$repo/scripts/smoke/fixtures/theme-image.jpg" -resize 2560x1440\! "$home/.config/vgshell/themes/$theme_card/backgrounds/preview.jpg"
  expect "the theme browser opens for the installed shot" ok ipc shell summon overlay vgs.themes '{"view":"themes"}'
  expect_poll "the installed theme browser reads its cards" true ipc smoke readDescendant overlay vgs.themes ThemeView loaded
  type_keys "$theme_card" || fail "typing the installed theme-browser card failed"
  expect_poll "the theme browser selects installed $theme_card" "\"$theme_card\"" ipc smoke readDescendant overlay vgs.themes ThemeView selectedName
  expect_poll "the installed theme browser image is ready" True selected_ready
  take "theme-browser-$1-installed-$theme_card"
  record_item "theme-browser-$1-installed-$theme_card" "$(theme_browser_box)"
  expect "the theme browser hides" ok ipc shell hide overlay vgs.themes
  expect_poll "the theme browser is gone" 0 layer_count vgs:overlay
  # The next mode's catalog shot must show the card as the catalog has it.
  rm -rf -- "${home:?}/.config/vgshell/themes/${theme_card:?}" "${themes_mismatch:?}"
}

# The wallpaper browser over a catalog package with the mode's look,
# flexoki-light in light and nord in every other mode, applied with two
# images, and a second monitor, which gives the browser its monitor scope.
# Each shot first reads the package's scheme published. The scene removes
# the monitor and restores the mode's theme, so a later scene starts from
# the run's own state.
wallpaper_output="VGS-SHOT"
# overlays_on OUTPUT: the live vgs:overlay layers on that output.
overlays_on() { hypr -j layers | python3 -c 'import json,sys; m=json.load(sys.stdin).get(sys.argv[1]); print(0 if m is None else sum(1 for lv in m["levels"].values() for l in lv if l["namespace"]=="vgs:overlay" and l["pid"]!=-1))' "$1"; }
# wallpaper_look NAME LOOK: the published scheme is LOOK, NAME's own.
wallpaper_look() { expect_poll "the wallpaper browser shows the $2 look of $1" "\"$2\"" ipc smoke themeValue scheme.mode; }
# wallpaper_images_of NAME: the image files the themes service's retained
# list holds for package NAME, sorted, as JSON.
wallpaper_images_of() { ipc smoke readInstance service vgs.themes images | py_reply 'import json,sys; i=json.load(sys.stdin)["images"] or []; print(json.dumps(sorted(x["background"] for x in i if x["theme"] == sys.argv[1])))' "$1"; }
scene_wallpaper-browser() { # MODE
  local name=nord look
  [[ $1 != light ]] || name=flexoki-light
  local theme_dir="$home/.config/vgshell/themes/$name"
  look="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tokens"]["scheme"]["mode"])' "$repo/themes/catalog/$name/theme.json")" || fail "the $name catalog package names no scheme for the wallpaper browser shot"
  # The runner's install writes the catalog marker, with no wallpapers, so
  # the Theme source ends on the download card.
  rm -rf -- "${theme_dir:?}"
  sandbox_vgshell theme install "$name" >/dev/null || fail "$name installs for the wallpaper browser shot"
  # The name shows under the rail while a.jpg is selected, for the sheets.
  python3 -c 'import json,sys; p=sys.argv[1]; t=json.load(open(p)); t["backgrounds"]={"a.jpg": "Ember Forest"}; json.dump(t, open(p, "w"), indent=2)' "$theme_dir/theme.json" \
    || fail "$name's theme.json takes a.jpg's name for the wallpaper browser shot"
  mkdir -p -- "$theme_dir/backgrounds"
  cp -- "$checkout/scripts/smoke/fixtures/theme-image.jpg" "$theme_dir/backgrounds/a.jpg"
  cp -- "$checkout/scripts/smoke/fixtures/theme-image.jpg" "$theme_dir/backgrounds/b.jpg"
  sandbox_vgshell theme apply "$name" >/dev/null || fail "$name applies for the wallpaper browser shot"
  expect_poll "$name is published for the wallpaper browser shot" "$name" ipc smoke themeName
  expect "the nested compositor adds a monitor for the wallpaper browser shot" ok hypr output create headless "$wallpaper_output"
  expect "vgs.themes enables for the wallpaper browser shot" ok ipc shell setPluginEnabled vgs.themes true
  expect_poll "vgs.themes is built for the wallpaper browser shot" True record_exists vgs.themes
  # In light set_mode published flexoki-light already, so the name proves
  # no apply; the service's images, which the browser opens on, must hold
  # the two the apply chose from. The service reads its sources for a
  # change only while a browser view is open, so the scene asks it to read.
  expect "the themes service reads its sources for the wallpaper browser shot" ok ipc vgs.themes invoke refresh-browser-data ''
  expect_poll "the themes service lists $name's two images for the wallpaper browser shot" '["a.jpg", "b.jpg"]' wallpaper_images_of "$name"
  expect "the wallpaper browser opens" ok ipc shell summon overlay vgs.themes '{"view":"wallpapers"}'
  expect_poll "the wallpaper browser maps" 1 layer_count vgs:overlay
  expect_poll "the wallpaper browser holds the keyboard" true ipc smoke activeFocusIn overlay vgs.themes
  expect_poll "the wallpaper browser reads its cards" true ipc smoke readDescendant overlay vgs.themes WallpaperView loaded
  expect_poll "the wallpaper browser is on $SHOT_OUTPUT" 1 overlays_on "$SHOT_OUTPUT"
  expect_poll "the wallpaper browser shows its monitor scope" true ipc smoke readDescendant overlay vgs.themes WallpaperView scoped
  park_pointer
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1"
  word_hover_shot "wallpaper-browser-$1-hover-scope" "This monitor"
  word_hover_shot "wallpaper-browser-$1-hover-source" "Show all"
  wallpaper_look "$name" "$look"
  hover_card "the pointer rests on the wallpaper browser's next card" && take_posed "wallpaper-browser-$1-hover"
  park_pointer
  type_keys a. || fail "typing the wallpaper browser's filter failed"
  expect_poll "the wallpaper browser's filter reaches the view" '"a."' ipc smoke readDescendant overlay vgs.themes WallpaperView filterText
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1-filter"
  type_keys -k Escape || fail "clearing the wallpaper browser's filter failed"
  expect_poll "Escape clears the wallpaper browser's filter" '""' ipc smoke readDescendant overlay vgs.themes WallpaperView filterText
  type_keys -k End || fail "End in the wallpaper browser failed"
  expect_poll "End selects the wallpaper download card" '"download"' wallpaper_selected_kind
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1-download"
  type_keys -M alt -k s -m alt || fail "Alt+S in the wallpaper browser failed"
  expect_poll "Alt+S shows every source's images" '"all"' ipc smoke readDescendant overlay vgs.themes WallpaperView source
  wallpaper_look "$name" "$look"
  take "wallpaper-browser-$1-all"
  type_keys -M alt -k s -m alt || fail "Alt+S back to the wallpaper theme source failed"
  expect_poll "the wallpaper browser returns to the theme source" '"theme"' ipc smoke readDescendant overlay vgs.themes WallpaperView source
  type_keys -k Home || fail "Home in the wallpaper browser failed"
  expect_poll "Home selects the first wallpaper image card" '"image"' wallpaper_selected_kind
  # Keep the loaded card while its file disappears, so Enter reaches the
  # real runner's missing-image refusal without changing the view's state.
  mv -- "$theme_dir/backgrounds" "$theme_dir/backgrounds-missing" || { fail "wallpaper-browser-$1-failure: backgrounds move failed"; return; }
  type_keys -k Return || fail "Enter on the missing wallpaper image failed"
  expect_poll "wallpaper-browser-$1-failure: the failure line is visible" True wallpaper_failure_shown
  if [[ $(wallpaper_failure_shown) == True ]]; then
    wallpaper_look "$name" "$look"
    take "wallpaper-browser-$1-failure"
  fi
  mv -- "$theme_dir/backgrounds-missing" "$theme_dir/backgrounds" || { fail "wallpaper-browser-$1-failure: backgrounds restore failed"; return; }
  expect "the wallpaper browser hides" ok ipc shell hide overlay vgs.themes
  expect_poll "the wallpaper browser is gone" 0 layer_count vgs:overlay
  expect "the wallpaper browser shot's monitor is removed" ok hypr output remove "$wallpaper_output"
  # Applying vgs restores its shipped Black wallpaper after the package's image.
  sandbox_vgshell theme apply vgs >/dev/null || fail "vgs applies after the wallpaper browser shot"
  expect_poll "Black is drawn after the wallpaper browser shot" 1 layer_count vgs:background
  rm -rf -- "${theme_dir:?}"
  set_mode "$1"
}

launcher_rows() { ipc smoke launcherRows overlay vgs.launcher; }
launcher_rows_labels() { launcher_rows | py_reply 'import json,sys; print(json.dumps([r[1] for r in json.load(sys.stdin)]))'; }
launcher_card_box() { ipc smoke descendantGeometry overlay vgs.launcher | py_reply 'import json,sys; print(json.dumps(next((r["box"] for r in json.load(sys.stdin) if r["type"] == "GlassSurface" and r["visible"]), None)))'; }
# settled_box HOST ID TYPE TEXT: `same` when two readings of that item's box
# a frame apart agree, `moving` when they differ.
settled_box() {
  local first second
  first="$(ipc smoke itemGeometry "$@")" || return 1
  sleep 0.05
  second="$(ipc smoke itemGeometry "$@")" || return 1
  [[ $first == \[* && $first == "$second" ]] && echo same || echo moving
}
launcher_file_listed() { launcher_rows | python3 -c 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and any(r[0] == "file" and r[1] == sys.argv[1] for r in json.loads(t)))' "$1"; }
launcher_listed() { launcher_rows | python3 -c 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and len(json.loads(t)) > 2)'; }
scene_launcher() { # MODE
  local second motion devtools
  # Dev Tools publishes its whole catalog, including unavailable tools.
  # A preceding scene must not add those providers to the fixed app fixture.
  devtools="$(plugin_enabled vgs.devtools)" || return 1
  if [[ $devtools == True ]]; then
    expect "Dev Tools is disabled for the fixed launcher fixture" ok ipc shell setPluginEnabled vgs.devtools false
    expect_poll "the Dev Tools provider is gone" False record_exists vgs.devtools
  fi
  expect "the launcher summons" ok ipc vgs.launcher invoke summon '{}'
  expect_poll "the launcher maps its overlay" 1 layer_count vgs:overlay
  expect_poll "the launcher holds the keyboard" true ipc smoke activeFocusIn overlay vgs.launcher
  take "launcher-$1-open"
  # The orbiting edge light: frames a moment apart, each proved to differ
  # from the one before, so the light is seen moving.
  for i in 1 2 3; do sleep 0.3; SHOT_SETTLE_S=1 take "launcher-$1-orbit-$i"; done
  type_keys sh || fail "typing the fixed application query failed"
  expect_poll "the launcher shows the fixed search rows" '["Shelly", "Shut down", "Avahi SSH Server Browser", "Sunshine", "Screenshot"]' launcher_rows_labels
  launcher_rows >"$SHOT_DIR/launcher-$1-results.json"
  # A resting result comparison must not depend on the caret's blink phase.
  motion="$(ipc smoke themeValue motion.scale)"
  cp -- "$theme_file" "$sandbox/launcher-theme.json"
  python3 - "$theme_file" <<'PYLAUNCHER'
import json, os, sys
path = sys.argv[1]
theme = json.load(open(path))
theme.setdefault("tokens", {}).setdefault("motion", {})["scale"] = 0
with open(path + ".tmp", "w") as out:
    json.dump(theme, out)
os.replace(path + ".tmp", path)
PYLAUNCHER
  expect_poll "the launcher result frame has stopped motion" 0 ipc smoke themeValue motion.scale
  take "launcher-$1-results"
  record_item "launcher-$1-results" "$(launcher_card_box)"
  cp -- "$sandbox/launcher-theme.json" "$theme_file.tmp"
  mv -T -- "$theme_file.tmp" "$theme_file"
  expect_poll "the launcher restores theme motion" "$motion" ipc smoke themeValue motion.scale
  type_keys -M ctrl -k a -m ctrl -k BackSpace || fail "clearing the fixed application query failed"
  type_keys -M ctrl -k b -m ctrl || fail "sending Ctrl+B failed"
  expect_poll "the launcher lists its categories" True launcher_listed
  take "launcher-$1-list"
  type_keys -k Down || fail "sending Down failed"
  expect_poll "Down selects the second row" 1 ipc smoke readInstance overlay vgs.launcher selectedIndex
  take "launcher-$1-selected"
  second="$(launcher_rows | python3 -c 'import json,sys; print(json.load(sys.stdin)[2][1])')" || second=""
  hover_text "the pointer rests on the launcher's third row" overlay vgs.launcher QQuickText "$second" \
    && expect_poll "the pointer selects the third row" 2 ipc smoke readInstance overlay vgs.launcher selectedIndex \
    && take_posed "launcher-$1-hover"
  # The file flyout: a right click on a file hit, then the pointer on one of
  # its entries, whose highlight draws over the flyout's glass.
  touch -- "$home/shots-flyout.txt"
  type_keys "f:shots-flyout" || fail "typing a file search failed"
  expect_poll "the file search lists the planted file" True launcher_file_listed shots-flyout.txt
  if file_at="$(centre_of "$(ipc smoke itemGeometry overlay vgs.launcher QQuickText shots-flyout.txt)")" && [[ $file_at != none ]] && read -r fx fy <<<"$file_at" && hover "$fx" "$fy" && right_click "$fx" "$fy"; then
    # The flyout grows in from the click; its entries hold still once it has.
    expect_poll "the flyout has opened" same settled_box overlay vgs.launcher QQuickText "Copy path"
    hover_text "the pointer rests on the flyout's Copy path" overlay vgs.launcher QQuickText "Copy path" && take_posed "launcher-$1-flyout"
  else
    fail "the right click on the planted file failed"
  fi
  park_pointer
  type_keys -k Escape -k Escape -k Escape || fail "sending Escape failed"
  expect_poll "the launcher closes" 0 layer_count vgs:overlay
  if [[ $devtools == True ]]; then
    expect "Dev Tools is restored after the launcher fixture" ok ipc shell setPluginEnabled vgs.devtools true
    expect_poll "Dev Tools is built again" True record_exists vgs.devtools
  fi
}

notify() { # APP SUMMARY BODY ACTIONS HINTS: prints the id
  "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify "$1" 0 "" "$2" "$3" "$4" "$5" 30000 | python3 -c 'import re,sys; print(re.search(r"uint32 (\d+)", sys.stdin.read()).group(1))'
}
notes() { ipc vgs.notifications invoke "$1" "${2:-}"; }
card_hovered() { ipc smoke layerItems vgs.notifications NotificationCard summary,hovered | py_reply 'import json,sys; print(any(v["hovered"] for s, r, v in json.load(sys.stdin) if v["summary"] == sys.argv[1]))' "$1"; }
card_centre() { ipc smoke layerItems vgs.notifications NotificationCard summary | python3 -c 'import json,sys; y0=int(sys.argv[2])
for screen, (x, y, w, h), v in json.load(sys.stdin):
    if v["summary"] == sys.argv[1]: print(x + w // 2, y0 + y + h // 2); break' "$1" "$bar_reserved"; }
on_screen() { notes status | python3 -c 'import json,sys; print(json.load(sys.stdin)["onScreen"])'; }
acme_emoji() { notes status | python3 -c 'import json,sys; print(json.load(sys.stdin)["slack"]["emoji"]["teams"].get("T0ACME", 0))'; }
slack_badges() { ipc smoke layerItems vgs.notifications NotificationCard showsBadge,app | python3 -c 'import json,sys; print(json.dumps([v["showsBadge"] for _, _, v in json.load(sys.stdin) if v["app"] == "Slack"][:3]))'; }
notification_refusal_actions() { # SUMMARY
  ipc smoke layerItems vgs.notifications CardSlot summary,actions | py_reply 'import json,sys
print(json.dumps(next(([a["label"] for a in v["actions"]] for _, _, v in json.load(sys.stdin) if v["summary"] == sys.argv[1]), None)))' "$1"
}
notification_refusal_shown() {
  ipc smoke layerItems vgs.notifications QQuickText objectName,text,visible,parent.opacity | py_reply 'import json,sys
print(any(v["objectName"] == "notificationCaption" and v["text"] == "The app no longer offers this action."
    and v["visible"] and v["parent.opacity"] == 1 for _, _, v in json.load(sys.stdin)))'
}
# notification_header_shot NAME: one shot of the open panel, with its
# header's box on the output recorded for a crop.
notification_header_box() {
  local layer
  layer="$(surface_box vgs:panel)" || return 1
  ipc smoke descendantGeometry panel vgs.notifications | py_reply 'import json,sys
t = sys.stdin.read().strip()
rows = json.loads(t) if t.startswith("[") else []
box = next((r["box"] for r in rows if r["type"] == "InboxHeader" and r["box"][3] > 0), None)
layer = json.loads(sys.argv[1])
print("absent" if box is None else json.dumps([layer[0] + box[0], layer[1] + box[1], box[2], box[3]]))' "$layer"
}
notification_header_shot() { # NAME
  take "$1"
  record_item "$1" "$(notification_header_box)"
}
# notification_header_shots MODE: the open inbox's header in each state of
# its controls, then the History's. A tree whose header holds the Sound
# and Do Not Disturb icons takes their four pairs; an older one takes its
# Silence switch on and off. The inbox opens with Sound on and Do Not
# Disturb off, so that state comes last: each step changes the header
# and the shot's stale-frame guard holds for every one.
notification_header_shots() { # MODE
  local state sound dnd states=(:on :off)
  ! tree_has shell/plugins/vgs.notifications/InboxHeader.qml "signal soundRequested" || states=(off:off on:on off:on on:off)
  for state in "${states[@]}"; do
    sound="${state%%:*}" dnd="${state#*:}"
    if [[ -n $sound ]]; then
      expect "Sound turns $sound for the header" "$sound" notes sound "$sound"
      expect_poll "the header reads Sound $sound" "$([[ $sound == on ]] && echo true || echo false)" ipc smoke readInstance panel vgs.notifications sound
    fi
    expect "Do Not Disturb turns $dnd for the header" "$dnd" notes silence "$dnd"
    expect_poll "the header reads Do Not Disturb $dnd" "$([[ $dnd == on ]] && echo true || echo false)" ipc smoke readInstance panel vgs.notifications silenced
    notification_header_shot "notifications-$1-header${sound:+-sound-$sound}-dnd-$dnd"
  done
  [[ -z $sound ]] || expect "Sound turns on after the header shots" on notes sound on
  expect "Do Not Disturb turns off after the header shots" off notes silence off
  expect "the History opens for its header" ok notes history
  expect_poll "the panel is the History" '"history"' ipc smoke readInstance panel vgs.notifications mode
  notification_header_shot "notifications-$1-header-history"
  expect "the inbox opens again after the History's header" ok notes panel
  expect_poll "the panel is the inbox again" '"inbox"' ipc smoke readInstance panel vgs.notifications mode
}
scene_notifications() { # MODE
  local ids=() at refusal_id refusal_key refusal_box
  local refusal_title="Lunch plans" refusal_body="Would noon at the usual spot work for you?"
  local refusal_hints='{"urgency": <byte 2>, "resident": <true>}'
  notes_on "Notifications shots"
  ids+=("$(notify smoke-build "Build finished" "vgs main is green in 2 min" '[]' '{}')")
  ids+=("$(notify smoke-power "Battery low" "12% left" '[]' '{"urgency": <byte 2>}')")
  ids+=("$(notify smoke-chat "New message" "Lunch at noon?" '["default", "Open", "reply", "Reply"]' '{}')")
  expect_poll "three toasts are on screen" 3 on_screen
  take "notifications-$1-toasts"
  at="$(card_centre "New message")" || at=""
  if [[ -n $at ]]; then
    # shellcheck disable=SC2086
    hover $at || fail "the hover over the actionable toast failed"
    expect_poll "the actionable toast reports the pointer" True card_hovered "New message"
    take_posed "notifications-$1-hover"
  else
    fail "the actionable toast has no card"
  fi
  park_pointer
  expect "the inbox opens" ok notes inbox
  expect_poll "the panel is the inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "notifications-$1-inbox"
  # A click on the newest notification runs its default action; the inbox
  # shows what is left.
  expect "a click on the newest notification is allowed" ok notes invoke-latest
  expect_poll "the clicked toast leaves the screen" 2 on_screen
  take "notifications-$1-inbox-clicked"
  notification_header_shots "$1"
  expect "the inbox closes" ok notes close
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen
  # Slack-shaped notifications, as Slack's web client titles them, from the
  # synthetic Slack under the sandbox's configuration: a direct message, a
  # group message past three people and a channel mention with the
  # workspace's custom emoji, each with the workspace's icon in place of its
  # bracketed name. An older revision draws the shortcode as text.
  [[ -n $rev ]] || expect_poll "acme's custom emoji are made" 1 acme_emoji
  ids=()
  ids+=("$(notify Slack "[acme] in eng-core" "Grace Hopper: @ada the build is green :smoke-party: ship it :smoke-party:" '["default", "View"]' '{"desktop-entry": <"slack">}')")
  ids+=("$(notify Slack "[acme] in ada, grace, alan, edsger, barbara" "alan: lunch at noon?" '["default", "View"]' '{"desktop-entry": <"slack">}')")
  ids+=("$(notify Slack "[acme] from Ada Lovelace" "Did you see the notes?" '["default", "View"]' '{"desktop-entry": <"slack">}')")
  expect_poll "three Slack toasts are on screen" 3 on_screen
  # An older revision's card has no workspace icon to read back.
  [[ -n $rev ]] || expect_poll "each Slack toast draws the workspace icon" '[true, true, true]' slack_badges
  take "notifications-$1-slack"
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen
  # Heights: a one-line card, a two-line card and one past its most lines,
  # which stops at the look's maximum height.
  ids=()
  ids+=("$(notify smoke-heights "Screenshot saved" "" '[]' '{}')")
  ids+=("$(notify smoke-heights "Download complete" "report.pdf is in Downloads" '[]' '{}')")
  ids+=("$(notify smoke-heights "Release notes" "$(printf 'A body long enough to run past every line the card may show. %.0s' $(seq 1 12))" '[]' '{}')")
  expect_poll "three height toasts are on screen" 3 on_screen
  take "notifications-$1-heights"
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen
  # Icons: a card whose icon the theme lacks, sent as notify-send --icon
  # sends it, and five VGS plugin notices with no icon of their own, with
  # the hints the core's shell.notify.send adds: no tone, info, danger,
  # success and warning, so the bell and each tone's icon show; then the
  # same cards in the inbox, over the black desktop and over a white one,
  # the lightest wallpaper the glass cards sit on.
  ids=()
  ids+=("$(notify smoke-power "Battery caution" "15% left, plug in soon" '[]' '{"image-path": <"vgs-smoke-themeless">}')")
  ids+=("$(notify Updates "Updates are ready" "" '[]' '{"x-vgs-plugin": <"vgs.updates">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Updates "Restart to finish updating" "" '[]' '{"x-vgs-plugin": <"vgs.updates">, "x-vgs-tone": <"info">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Power "Battery critical" "Suspending in 2 minutes" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-tone": <"danger">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Power "Charging resumed" "" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-tone": <"success">, "x-vgs-click": <"none">}')")
  ids+=("$(notify Power "Battery saver is on" "Background sync pauses until you plug in" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-tone": <"warning">, "x-vgs-click": <"none">}')")
  expect_poll "six icon toasts are on screen" 6 on_screen
  take "notifications-$1-icons"
  expect "the inbox opens on the icon cards" ok notes inbox
  expect_poll "the panel is the inbox for the icon cards" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "notifications-$1-icons-inbox"
  solid_png "$home/white.png" 640 360 255 255 255 || fail "the white desktop image was not written"
  bg_state_names "$home/white.png" || fail "the white desktop's state file was not written"
  expect_poll "the white desktop image is ready" "$home/white.png ready" background_image_on "$main_name"
  # On the narrow output (100,100) is a card's shadow, not the desktop.
  expect_poll "the desktop draws white" ffffff pixel 2 "$((mon_h - 2))"
  take "notifications-$1-icons-inbox-white"
  bg_state_names "$repo/themes/vgs/backgrounds/black.png" || fail "the black desktop's state file was not written"
  expect_poll "the black desktop image is ready again" "$repo/themes/vgs/backgrounds/black.png ready" background_image_on "$main_name"
  expect "the inbox closes after the icon cards" ok notes close
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing notification $id failed"
  done
  expect "the history clears" ok notes clear-history
  expect_poll "no toast is left" 0 on_screen

  # Withdraw Edit after the card offers it. The stale choice exercises
  # the same refusal in both revisions of the screenshot pair.
  refusal_id="$(notify smoke-chat "$refusal_title" "$refusal_body" '["edit", "Edit"]' "$refusal_hints")" ||
    { fail "the refusal notification could not be sent"; return; }
  shots_baseline_safety expect_poll "the refusal fixture initially offers Edit" '["Edit", "Dismiss"]' notification_refusal_actions "$refusal_title"
  refusal_key="$(ipc smoke modelRows vgs.notifications rows key,summary | py_reply 'import json,sys
print(next((k for k, s in json.load(sys.stdin) if s == sys.argv[1]), "absent"))' "$refusal_title")"
  "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.Notify smoke-chat "$refusal_id" "" "$refusal_title" "$refusal_body" '[]' "$refusal_hints" 30000 >/dev/null ||
    { fail "withdrawing Edit failed"; return; }
  shots_baseline_safety expect_poll "the app has withdrawn Edit" '["Dismiss"]' notification_refusal_actions "$refusal_title"
  shots_baseline_safety expect "a stale Edit press keeps the toast on screen" held notes choose "{\"key\":\"$refusal_key\",\"choice\":\"action:edit\"}"
  shots_baseline_safety expect_poll "the notification draws the action refusal" True notification_refusal_shown
  # Capture the lit tray in one frame. Its dismissal clock keeps running
  # while the capture waits for matching frames.
  SHOT_SETTLE_S=0 take_posed "notifications-$1-action-refused"
  refusal_box="$(nl_stack_box "$refusal_title")" || refusal_box=unreadable
  shots_baseline_safety expect "the action refusal is still drawn after capture" True notification_refusal_shown
  record_item "notifications-$1-action-refused" "$refusal_box"
  expect "the refusal fixture is dismissed" ok notes dismiss-latest
  expect_poll "the refusal fixture leaves" 0 on_screen
  expect "the refusal fixture is cleared from history" ok notes clear-history
}

# The notification-limits scene: the longest notice each of twenty-one senders
# writes, worded and hinted as its own code sends it: a plugin's through
# the core's shell.notify.send (PluginLogic.notifyArgv: the manifest name
# as the app, x-vgs-plugin, x-vgs-click none without actions, tone, icon,
# a page reference's words with the reference in x-vgs-page, transient),
# the core's as "VGS" from plugin "core", Automations' engine
# (AutomationsLogic.notifySendArgs), Capture's helper (capture.py's
# Notify, resident) and the synthetic Slack of the notifications scene.
# Angle-bracket parts of each text are filled with made-up values.
nl_theme_title="Paper Dawn: some text may be hard to read"
# nl_q TEXT: TEXT as a GVariant string, so gdbus never reads it as
# another type.
nl_q() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1], ensure_ascii=False))' "$1"; }
nl_send() { # APP SUMMARY BODY ACTIONS HINTS
  notify "$(nl_q "$1")" "$(nl_q "$2")" "$(nl_q "$3")" "$4" "$5" >/dev/null || fail "notification-limits: \"$2\" could not be sent"
}
# nl_plugin APP PLUGIN URGENCY TONE ICON ACTIONS EXTRA TITLE BODY: a notice
# as the core delivers a plugin's shell.notify.send; EXTRA is more hints.
nl_plugin() {
  local hints
  hints="{\"x-vgs-plugin\": <$(nl_q "$2")>, \"urgency\": <byte $3>"
  [[ $6 != '[]' ]] || hints+=', "x-vgs-click": <"none">'
  [[ -z $4 ]] || hints+=", \"x-vgs-tone\": <$(nl_q "$4")>"
  [[ -z $5 ]] || hints+=", \"x-vgs-icon\": <$(nl_q "$5")>"
  hints+="${7:+, $7}}"
  nl_send "$1" "$8" "$9" "$6" "$hints"
}
nl_notice() { # INDEX DIR
  case $1 in
    1) nl_plugin VGS core 1 warning triangle-alert '[]' "" "$nl_theme_title" \
         $'Muted text on panel backgrounds\nFaint text on the main background\nKey hints on raised panel backgrounds\nAccent text on inset panel backgrounds\nSelected row text on selected row backgrounds\nTooltip details on tooltip backgrounds' ;;
    2) nl_plugin "Google Drive" vgs.google-drive 1 warning cloud-alert '["default", "Set up two-way sync"]' "" "Google Drive sync stopped" \
         "Documents, Photos and Projects need setup for two-way sync." ;;
    3) nl_send Automations "Back up photos failed" \
         $'Failed 4 times since 07:00\nrsync: [sender] write error: Broken pipe (32) while copying Pictures/2026/11/IMG_4821.HEIC to nas:/volume1/photos/2026' '[]' \
         "{\"urgency\": <byte 2>, \"x-vgs-avatar\": <\"calendar-clock\">, \"x-vgs-icon\": <\"circle-x\">, \"x-vgs-tone\": <\"danger\">, \"x-vgs-click\": <\"open\">, \"x-vgs-open\": <$(nl_q "$2/back-up-photos.log")>}" ;;
    4) nl_send Capture "Recording saved" \
         $'/home/alex/Videos/Recording 2026-11-12 14-03-22.mp4\nProcessing failed, so the recording is kept as recorded.' \
         '["default", "Open", "show", "Show"]' \
         "{\"x-vgs-icon\": <\"camera\">, \"x-vgs-tone\": <\"success\">, \"image-path\": <$(nl_q "$2/recording.png")>, \"resident\": <true>}" ;;
    5) nl_plugin Jarvis vgs.jarvis 1 info message-circle-plus '[]' "" "New conversation" \
         "This conversation reached Jarvis's memory limit. Jarvis is still answering your new message. Earlier messages remain in the console's History." ;;
    6) nl_plugin Jarvis vgs.jarvis 1 warning vgs-letter-j '["default", "Show problems"]' '"transient": <true>' "VGS restarted Jarvis" \
         "The reply from the AI model stopped too early. This is a new conversation, so say your request again." ;;
    7) nl_plugin "Agent Warden" vgs.agent-warden 1 "" "" '["default", "Open vsys"]' "" "An agent is near its memory limit" \
         "claude in vgs-2463 is using 7.4 GB. Agent Warden slows it at 8 GB to keep your computer responsive. Open vsys to stop work you do not need." ;;
    8) nl_plugin Scratchpads vgs.scratchpads 1 warning app-window '[]' '"x-vgs-page": <"[Plugins](page:vgs.scratchpads/Settings)">' \
         "Pad kitty cannot open" \
         "Another pad uses the window class scratch-notes. Give each pad its own window class in Plugins." ;;
    9) nl_plugin "Remote desktop" vgs.remote-desktop 1 info screen-share '[]' '"x-vgs-page": <"[Remote desktop Setup](page:vgs.remote-desktop/Setup)">' "Could not connect" \
         "px13 has no remote desktop server. On that computer, install gliff from Remote desktop Setup." ;;
    10) nl_plugin Themes vgs.themes 1 warning palette '[]' "" "Rose Pine Dawn is partly applied" \
         "Some applications did not change. The Themes panel lists them." ;;
    11) nl_plugin Notifications vgs.notifications 1 danger square-terminal '[]' "" "The file did not open" \
         "VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it." ;;
    12) nl_plugin Lock vgs.lock 2 danger lock-open '[]' "" "The session was not locked before sleep" \
         "Another lock screen may be running. Stop it so that VGS can lock the session before sleep." ;;
    13) nl_plugin "Web Apps" vgs.webapps 1 warning "" '[]' "" "Web app did not open" \
         "No browser here opens a site in its own window. Install Chromium, Google Chrome, Brave, Vivaldi or Microsoft Edge." ;;
    14) nl_plugin Clipboard vgs.clipboard 1 warning clipboard-list '[]' '"transient": <true>' "Copy failed" "Try again." ;;
    15) nl_plugin "Agent Debug" vgs.agent-debug 1 warning bug '["default", "Diagnose"]' "" "Could not install tools" \
         "python-pyqt6, qt6-webengine and wl-clipboard." ;;
    16) nl_plugin "Passwordless Sudo" vgs.sudo 1 warning circle-question-mark '[]' "" "Passwordless sudo may be on or off" \
         "VGS could not read it after this change." ;;
    17) nl_plugin Power vgs.power 1 danger circle-alert '[]' "" "Could not switch user" "This action is not available on this computer now." ;;
    18) nl_plugin Windows vgs.windows 1 "" lock-open '[]' '"transient": <true>' "Group unlocked" "" ;;
    19) nl_plugin VGS core 1 warning terminal '[]' "" "SSH session" \
         "The session opened in your existing terminal. VGS could not confirm keyboard focus there." ;;
    20) nl_plugin "VGS Components" vgs.gallery 1 success check '[]' "" "Theme saved" "Paper Dawn is in your theme list." ;;
    21) nl_send Slack "[acme] from Ada Lovelace" \
         "I went through the release notes for 4.2 and left comments on the migration section. The rollback steps still mention the old config path, and the screenshots in the setup guide show the previous settings layout. Can you take the docs part? I will update the changelog and tag the release once CI is green. Also, the demo for Thursday moved to 15:00, so we have a bit more time to test the import flow." \
         '["default", "View"]' '{"desktop-entry": <"slack">}' ;;
  esac
}
nl_count=21
nl_batch=7
# The box around every card on screen, on the output: the stack's layer
# starts under the bar, as card_centre reads it.
nl_stack_box() { # [SUMMARY]
  ipc smoke layerItems vgs.notifications NotificationCard summary | py_reply 'import json,sys
boxes = [b for _, b, v in json.load(sys.stdin) if b[2] > 0 and b[3] > 0 and (not sys.argv[2] or v["summary"] == sys.argv[2])]
top = int(sys.argv[1])
if not boxes: print("absent"); sys.exit()
x0, y0 = min(b[0] for b in boxes), min(b[1] for b in boxes)
x1, y1 = max(b[0] + b[2] for b in boxes), max(b[1] + b[3] for b in boxes)
print(json.dumps([x0, top + y0, x1 - x0, y1 - y0]))' "$bar_reserved" "${1:-}"
}
nl_panel_box() {
  local layer
  layer="$(surface_box vgs:panel)" || return 1
  ipc smoke instanceGeometry panel vgs.notifications | py_reply 'import json,sys
box = json.load(sys.stdin); layer = json.loads(sys.argv[1])
print(json.dumps([layer[0] + box[0], layer[1] + box[1], box[2], box[3]]) if box[2] > 0 and box[3] > 0 else "absent")' "$layer"
}
# nl_settled CMD...: `same` when two readings of CMD a frame or more apart
# agree, else `moving`.
nl_settled() {
  local first second
  first="$("$@")" || return 1
  sleep 0.1
  second="$("$@")" || return 1
  [[ -n $first && $first != absent && $first == "$second" ]] && echo same || echo moving
}
nl_slack_badge() { ipc smoke layerItems vgs.notifications NotificationCard showsBadge,app | py_reply 'import json,sys; print(json.dumps([v["showsBadge"] for _, _, v in json.load(sys.stdin) if v["app"] == "Slack"]))'; }
nl_rows() { ipc smoke readInstance panel vgs.notifications rows | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
nl_selected() {
  local key rows
  key="$(ipc smoke readInstance panel vgs.notifications selectedKey)" || return
  rows="$(ipc smoke readInstance panel vgs.notifications rows)" || return
  python3 -c 'import json,sys
key = json.loads(sys.argv[1]); rows = [] if sys.argv[2] == "absent" else json.loads(sys.argv[2])
print(next((row["summary"] for row in rows if row["key"] == key), "none"))' "$key" "$rows"
}
# nl_view_place: the inbox view's `contentY travel height`, whole pixels.
nl_view_place() { ipc smoke notificationViewHolding panel vgs.notifications | py_reply 'import json,sys; v=json.load(sys.stdin); print("%d %d %d" % (round(v["contentY"]), round(v["contentHeight"] - v["height"]), round(v["height"])))'; }
# nl_wheel_point: a point on the output inside the inbox view, in its side
# room for the cards' shadows (CardScroll's look.stack.pad, 40), past each
# card's hover area, which is the card's width (Panel.qml's slots), so a
# wheel there hovers no card.
nl_wheel_point() {
  local layer
  layer="$(surface_box vgs:panel)" || return 1
  ipc smoke notificationViewHolding panel vgs.notifications | py_reply 'import json,sys
box = json.load(sys.stdin)["box"]; layer = json.loads(sys.argv[1])
print("%d %d" % (layer[0] + box[0] + 12, layer[1] + box[1] + box[3] / 2))' "$layer"
}
# nl_arrow_point SUMMARY: the output centre of the open arrow on the inbox
# card titled SUMMARY, or `absent`.
nl_arrow_point() {
  local layer
  layer="$(surface_box vgs:panel)" || return 1
  ipc smoke descendantGeometry panel vgs.notifications | py_reply 'import json,sys
rows = json.load(sys.stdin); layer = json.loads(sys.argv[2])
card = next((i for i, r in enumerate(rows) if r["type"] == "NotificationCard" and r["text"] == sys.argv[1] and r["visible"]), None)
def under(i):
    while i >= 0:
        if i == card: return True
        i = rows[i]["parent"]
    return False
arrow = None if card is None else next((r for i, r in enumerate(rows) if r["name"] == "notificationOpenArrow" and r["visible"] and under(i)), None)
print("absent" if arrow is None else "%d %d" % (layer[0] + arrow["box"][0] + arrow["box"][2] / 2, layer[1] + arrow["box"][1] + arrow["box"][3] / 2))' "$1" "$layer"
}
nl_toasts_shot() { # NAME
  local box
  expect_poll "$1: the cards on screen hold still" same nl_settled nl_stack_box
  box="$(nl_stack_box)" || box=unreadable
  take "$1"
  record_item "$1" "$box"
}
# nl_hover_shot NAME SUMMARY: the pointer on that toast, its buttons shown
# once its lift and their fade, both look.motion.duration.short4 from the
# same hover, have ended.
nl_hover_shot() {
  local at box
  at="$(card_centre "$2")" || at=""
  [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "$1: the toast \"$2\" has no card"; return; }
  # shellcheck disable=SC2086
  hover $at || { fail "$1: the hover over \"$2\" failed"; return; }
  expect_poll "$1: the toast reports the pointer" True card_hovered "$2"
  expect_poll "$1: the hovered cards hold still" same nl_settled nl_stack_box
  box="$(nl_stack_box)" || box=unreadable
  take_posed "$1"
  record_item "$1" "$box"
  park_pointer
}
nl_panel_shot() { # NAME TAKE
  local box
  expect_poll "$1: the inbox holds still" same nl_settled nl_view_place
  box="$(nl_panel_box)" || box=unreadable
  "$2" "$1"
  record_item "$1" "$box"
}
# nl_list_shots MODE: the inbox from its top, then a page at a time by the
# wheel, each page the view less its two fades (look.stack.fadeHeight 96
# and look.stack.headerFadeHeight 48) past the one before, to its end.
nl_list_shots() {
  local page=1 place point y travel h start x0 y0
  nl_panel_shot "notification-limits-$1-list-1" take
  point="$(nl_wheel_point)" || point=""
  [[ $point =~ ^[0-9]+\ [0-9]+$ ]] || { fail "the inbox view has no wheel point: $point"; return; }
  read -r x0 y0 <<<"$point"
  while (( page < 8 )); do
    place="$(nl_view_place)" || place=""
    [[ $place =~ ^-?[0-9]+\ -?[0-9]+\ [0-9]+$ ]] || { fail "the inbox view is unreadable: $place"; return; }
    read -r y travel h <<<"$place"
    (( y < travel )) || return 0
    start=$y
    for _ in $(seq 1 60); do
      wheel "$x0" "$y0" 1 || { fail "the wheel over the inbox failed"; return; }
      expect_poll "the inbox settles after a wheel notch" same nl_settled nl_view_place
      place="$(nl_view_place)" || place=""
      [[ $place =~ ^-?[0-9]+\ -?[0-9]+\ [0-9]+$ ]] || { fail "the inbox view is unreadable: $place"; return; }
      read -r y travel h <<<"$place"
      (( y < travel && y - start < h - 144 )) || break
    done
    park_pointer
    page=$((page + 1))
    nl_panel_shot "notification-limits-$1-list-$page" take
  done
  fail "the inbox did not reach its end in 8 pages"
}
# nl_open_shot MODE: the theme check card, the oldest, selected by the
# arrow keys and open: by its selection on a tree whose card opens so, or
# by a press on its open arrow. A tree with neither takes no shot.
nl_open_shot() {
  local how at
  if tree_has shell/plugins/vgs.notifications/NotificationCard.qml '"notificationOpenArrow"'; then how=arrow
  elif tree_has shell/plugins/vgs.notifications/NotificationCard.qml 'property bool open:'; then how=selection
  else how=closed
  fi
  for _ in $(seq 1 30); do
    [[ $(nl_selected) != "$nl_theme_title" ]] || break
    type_keys -k Down || { fail "the Down key in the inbox failed"; return; }
  done
  expect_poll "the theme check card is selected" "$nl_theme_title" nl_selected
  if [[ $how == arrow ]]; then
    expect_poll "the theme check card stays closed while selected" false ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$nl_theme_title" open
    at="$(nl_arrow_point "$nl_theme_title")" || at=""
    [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "the theme check card has no open arrow: $at"; return; }
    # shellcheck disable=SC2086
    hover $at && click $at || { fail "the press on the open arrow failed"; return; }
    park_pointer
  fi
  if [[ $how != closed ]]; then
    expect_poll "the theme check card is open" true ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$nl_theme_title" open
  fi
  expect_poll "the open card holds still" same nl_settled ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$nl_theme_title" height
  nl_panel_shot "notification-limits-$1-list-open" take_posed
}
# The selected Capture card exposes a real action tooltip in both trees.
# Keep the old wording in the baseline and the final keys in the after
# image; native shortcut controls separately prove the anchor and delivery.
nl_action_hint_shot() { # MODE
  local rect x y
  for _ in $(seq 1 30); do
    [[ $(nl_selected) != "Recording saved" ]] || break
    type_keys -k Up || { fail "the Up key before the action hint failed"; return; }
  done
  expect_poll "the Capture card is selected for its action hint" "Recording saved" nl_selected
  expect_poll "the Capture card holds still for its action hint" same nl_settled ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "Recording saved" height
  rect="$(ipc smoke scopedWindowGeometry panel vgs.notifications NotificationCard "Recording saved" PillButton Open)" || return
  [[ $rect == \[* ]] || { fail "the Capture Open action has no box: $rect"; return; }
  read -r x y < <(at_centre vgs:panel "$rect") || return
  hover "$x" "$y" || { fail "the Capture Open action hover failed"; return; }
  expect_poll "the Capture Open action tooltip is shown" True nl_action_hint_opened
  nl_panel_shot "notification-limits-$1-action-hint" take_posed
  park_pointer
}
nl_action_hint_opened() {
  ipc smoke itemValues panel vgs.notifications Tooltip text,opened,anchorItem.text | py_reply 'import json,sys;print(any(t.get("opened") is True and t.get("text") and t.get("anchorItem.text")=="Open" for t in json.load(sys.stdin)))'
}
# The title, title plus one message line, and title plus two message lines
# share the ordinary pill. The inbox's explicit three-, four- and
# twelve-line messages bracket the tall-card boundary and show the same
# icon top before and after expansion. On a tree without expansion the
# matching selected frame records its actual closed card.
nl_boundary_shots() { # MODE
  local mode="$1" lines body title box at layer
  for lines in 3 4 12; do
    body="$(python3 -c 'import sys; print("\n".join("Line %d" % n for n in range(1, int(sys.argv[1]) + 1)))' "$lines")" || return
    title="Message with $lines lines"
    if (( lines == 12 )); then
      title="A notification title long enough to be cut on a closed card and shown in full when the list card opens"
    fi
    nl_send smoke-boundary "$title" "$body" '[]' '{"x-vgs-icon": <"bell">}'
    nl_send smoke-boundary "Download complete" "report.pdf is in Downloads" '[]' '{"x-vgs-icon": <"cloud-download">}'
    expect "the boundary inbox opens" ok notes inbox
    expect_poll "the boundary inbox holds focus" true ipc smoke activeFocusWithin panel vgs.notifications QQuickColumn
    expect_poll "the boundary inbox lists both cards" 2 nl_rows
    nl_panel_shot "notification-limits-$mode-boundary-$lines-closed" take
    if (( lines == 12 )); then
      box="$(ipc smoke descendantGeometry panel vgs.notifications)" || return
      layer="$(surface_box vgs:panel)" || return
      at="$(python3 -c 'import json,sys
rows=json.loads(sys.argv[1]); layer=json.loads(sys.argv[2]); title=sys.argv[3]
card=next((r for r in rows if r["type"] == "NotificationCard" and r["text"] == title and r["visible"]), None)
print("absent" if card is None else "%d %d" % (layer[0]+card["box"][0]+card["box"][2]/2, layer[1]+card["box"][1]+card["box"][3]/2))' "$box" "$layer" "$title")" || return
      [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "the boundary card has no hover point: $at"; return; }
      # shellcheck disable=SC2086
      hover $at || { fail "the boundary card hover failed"; return; }
      expect_poll "the boundary card reports the hover" true ipc smoke readMatchingDescendant panel vgs.notifications NotificationCard summary "$title" hovered
      nl_panel_shot "notification-limits-$mode-boundary-$lines-hover" take_posed
      park_pointer
    fi
    type_keys -k Down || { fail "the boundary inbox Down key failed"; return; }
    expect_poll "the boundary card is selected" "$title" nl_selected
    nl_panel_shot "notification-limits-$mode-boundary-$lines-selected" take
    expect "the boundary inbox closes" ok notes close
    notes_clear "Notification limits boundary"
    expect "the boundary history clears" ok notes clear-history
  done
}
scene_notification-limits() { # MODE
  local mode="$1" dir="$home/notification-limits" found slack_made=false tool_made=false i
  found="$(plugin_enabled vgs.notifications)" || found=unreadable
  [[ $found == True || $found == False ]] || { fail "the notifications' enablement is unreadable: $found"; return; }
  if [[ $found == True ]]; then
    expect "the notifications stop to read the synthetic Slack" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "the notifications service is gone" False record_exists vgs.notifications
  fi
  mkdir -p -- "$dir"
  solid_png "$dir/recording.png" 320 180 46 84 122 || fail "the recording thumbnail was not written"
  # The synthetic Slack and a libsecret that holds no token, as the
  # notifications scene sets them up; the service reads them at its start.
  if [[ ! -e $home/.config/Slack ]]; then
    mkdir -p -- "$home/.config/Slack"
    cp -R -- "$checkout/scripts/smoke/fixtures/slack/." "$home/.config/Slack/"
    slack_made=true
  fi
  if [[ ! -e $shim/secret-tool ]]; then
    printf '#!/usr/bin/env bash\nexit 1\n' >"$shim/secret-tool"
    chmod 755 "$shim/secret-tool"
    tool_made=true
  fi
  notes_on "Notification limits"
  for (( i = 1; i <= nl_count; i++ )); do
    nl_notice "$i" "$dir"
    (( i % nl_batch == 0 || i == nl_count )) || continue
    expect_poll "batch $(( (i + nl_batch - 1) / nl_batch )) is on screen" "$(( i - (i - 1) / nl_batch * nl_batch ))" on_screen
    (( i != nl_count )) || expect_poll "the Slack card draws the workspace icon" '[true]' nl_slack_badge
    nl_toasts_shot "notification-limits-$mode-toasts-$(( (i + nl_batch - 1) / nl_batch ))"
    if (( i == nl_batch )); then
      nl_hover_shot "notification-limits-$mode-hover-short" "An agent is near its memory limit"
      nl_hover_shot "notification-limits-$mode-hover-wide" "Google Drive sync stopped"
    fi
    notes_clear "Notification limits batch"
    expect "the batch leaves the history" ok notes clear-history
  done
  # A card of a title alone, as the notifications scene sends Power's, one
  # of a title and one message line, and Remote desktop's two-line card, so
  # a card's corner shows at each height.
  nl_send Power "Charging resumed" "" '[]' '{"x-vgs-plugin": <"vgs.power">, "x-vgs-icon": <"plug-zap">, "x-vgs-tone": <"success">, "x-vgs-click": <"none">}'
  nl_send smoke-heights "Download complete" "report.pdf is in Downloads" '[]' '{"x-vgs-icon": <"cloud-download">}'
  nl_send smoke-heights "Files uploaded" $'report.pdf is in Documents\nphoto.jpg is in Pictures' '[]' '{"x-vgs-icon": <"cloud-upload">}'
  expect_poll "the three short toasts are on screen" 3 on_screen
  nl_toasts_shot "notification-limits-$mode-toasts-short"
  notes_clear "Notification limits short toasts"
  expect "the short toasts leave the history" ok notes clear-history
  nl_boundary_shots "$mode"
  for (( i = 1; i <= nl_count; i++ )); do nl_notice "$i" "$dir"; done
  expect "the inbox opens on every notice" ok notes inbox
  expect_poll "the panel is the inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  expect_poll "the inbox holds its list focus" true ipc smoke activeFocusWithin panel vgs.notifications QQuickColumn
  expect_poll "the inbox lists every notice" "$nl_count" nl_rows
  nl_list_shots "$mode"
  nl_open_shot "$mode"
  nl_action_hint_shot "$mode"
  park_pointer
  expect "the inbox closes" ok notes close
  expect "the history clears after the inbox" ok notes clear-history
  notes_off "Notification limits"
  if [[ $found == True ]]; then
    expect "the notifications return to on" ok ipc shell setPluginEnabled vgs.notifications true
    expect_poll "the notifications service is built again" True record_exists vgs.notifications
  fi
  [[ $tool_made == false ]] || rm -f -- "${shim:?}/secret-tool"
  [[ $slack_made == false ]] || rm -rf -- "${home:?}/.config/Slack"
  rm -rf -- "${dir:?}"
}

# The notification-actions scene: one toast with five actions, four of the
# sender's and the shell's Dismiss, over a title and a two-line message,
# with the pointer on it, so its first two labels and the overflow show
# over the faded text.
scene_notification-actions() { # MODE
  local summary="Recording saved"
  notes_on "Notification actions"
  nl_send Capture "$summary" $'/home/alex/Videos/Recordings/2026/Recording 2026-11-12 14-03-22.mp4\nProcessing failed, so the recording is kept as recorded.' \
    '["sync", "Set up two-way sync", "open", "Open recording", "folder", "Show in folder", "copy", "Copy link"]' \
    '{"x-vgs-icon": <"camera">, "x-vgs-tone": <"success">, "resident": <true>}'
  expect_poll "the five-action toast is on screen" 1 on_screen
  nl_hover_shot "notification-actions-$1-hover" "$summary"
  notes_off "Notification actions"
}

# Scroll through the bar's own buttons before using a widget's geometry:
# clipped widgets keep their boxes, but take no pointer input there.
bar_widget_reveal() { # ID
  local action x y box rect previous=""
  smoke_poll_tries 200 1
  for _ in $(seq 1 "$smoke_poll_n"); do
    box="$(ipc smoke instanceGeometry "$(bar_key)" "$1")" || return 1
    if [[ $box == \[* && $box == "$previous" ]]; then
      action="$(ipc smoke barParticipationGeometry "$(bar_key)" | py_reply 'import json,sys
data=json.load(sys.stdin)
for section in data["sections"]:
    for widget in section["drop"]["widgets"]:
        if widget["locator"]["id"] != sys.argv[1]: continue
        shown=section["drop"].get("shown")
        x, width=widget["x"], widget["width"]
        side=section["section"]
        if shown is not None and x < shown["x"] - 0.5: print("bar-zone-" + side + "-start")
        elif shown is not None and x + width > shown["x"] + shown["width"] + 0.5: print("bar-zone-" + side + "-end")
        else: print("ready")
        sys.exit()
print("absent")' "$1")" || return 1
      case $action in
        ready) return 0 ;;
        bar-zone-*-start|bar-zone-*-end)
          # The bar is a mount, not a passive Layers entry.
          rect="$(ipc smoke descendantGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys
rows=json.load(sys.stdin)
print(json.dumps(next((r["box"] for r in rows if r["name"] == sys.argv[1] and r["visible"]), None)))' "$action")" || return 1
          [[ $rect == \[* ]] || return 1
          read -r x y <<<"$(centre_of "$rect")" || return 1
          hover "$((x + 1))" "$y" || return 1
          if [[ $(ipc smoke readMatchingDescendant "$(bar_key)" vgs.bar BarItem objectName "$action" hovered) != true ]]; then
            sleep 0.2
            continue
          fi
          click "$x" "$y" || return 1
          box="" ;;
        *) return 1 ;;
      esac
    fi
    previous="$box"
    sleep 0.2
  done
  return 1
}
# hover_widget LABEL ID [BOX_READER]: the pointer on the centre of bar
# widget ID, or of the box BOX_READER ID prints once the widget is
# revealed, arriving by two motions.
widget_box() { ipc smoke instanceGeometry "$(bar_key)" "$1"; }
hover_widget() {
  local at x y
  bar_widget_reveal "$2" || { fail "$1: widget $2 could not be revealed"; return 1; }
  at="$(centre_of "$("${3:-widget_box}" "$2")")" || at=none
  if [[ $at == none ]]; then fail "$1: widget $2 has no box"; return 1; fi
  read -r x y <<<"$at"
  if ! hover "$((x - 6))" "$y" || ! hover "$x" "$y"; then fail "$1: the hover failed"; return 1; fi
}
tooltip_opened() { ipc smoke readDescendant "$(bar_key)" "$1" Tooltip opened; }
# The agent warden's runtime dir and vsys's own status fixtures.
warden_dir="$rt_dir/agent-warden"
warden_fixtures="$repo/scripts/smoke/fixtures/agent-warden"
# warden_put NAME AGE [KIND]: status-NAME.json with its time and every
# event's set AGE seconds before now, and every event's kind set to KIND
# when given, replaced into place by rename; prints the time.
warden_put() {
  python3 - "$warden_fixtures/status-$1.json" "$warden_dir" "$2" "${3:-}" <<'PY'
import json, os, sys, time
source, target, age, kind = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]
doc = json.load(open(source))
moment = int(time.time()) - age
doc["time"] = moment
for event in doc["events"]:
    event["time"] = moment
    if kind:
        event["kind"] = kind
tmp = os.path.join(target, "status.tmp.%d" % os.getpid())
with open(tmp, "w") as out:
    json.dump(doc, out)
os.replace(tmp, os.path.join(target, "status.json"))
print(moment)
PY
}
warden_detail_state() { ipc vgs.agent-warden invoke status '' | py_reply 'import json,sys; d=json.load(sys.stdin).get("detail"); print(d["state"] if d else "unpublished")'; }
# warden_status NAME STATE: the warden's status-NAME.json written fresh,
# read back as STATE, so a surface never shows the status gone stale.
warden_status() {
  warden_put "$1" 0 >/dev/null || fail "writing the warden's $1 status failed"
  expect_poll "the warden reads its $1 status as $2" "$2" warden_detail_state
}
# The pointer on each bar widget: the tooltip of each widget that declares
# one, open, and the hover of the launcher's widget, which declares none; then
# the bar at rest, which a run that starts with this scene has drawn since
# before its first shot.
scene_bar() { # MODE
  local id
  warden_status calm warn
  for id in vgs.agent-warden vgs.updates; do
    hover_widget "the pointer rests on $id" "$id" || continue
    expect_poll "the $id tooltip opens" true tooltip_opened "$id"
    take_posed "bar-$1-tip-${id#vgs.}"
    park_pointer
    expect_poll "the $id tooltip closes" false tooltip_opened "$id"
  done
  hover_widget "the pointer rests on the launcher's widget" vgs.launcher \
    && { ! "$launcher_entry_item" || expect_poll "the launcher's widget shows its hover" true ipc smoke readDescendant "$(bar_key)" vgs.launcher BarItem hovered; } \
    && take_posed "bar-$1-hover-launcher"
  park_pointer
  take "bar-$1"
}

# The pointer on each first-party bar widget the sandbox draws, its tooltip
# open; a widget whose plugin draws no bar item here, for a device or
# program the sandbox lacks, is named and not shot.
widget_centre() { python3 -c 'import json,sys; t=sys.argv[1]; r=json.loads(t) if t.startswith("[") else None; print("%d %d" % (r[0] + r[2] / 2, r[1] + r[3] / 2) if r and r[2] > 0 and r[3] > 0 else "none")' "$1"; }
# tooltip_anchor_box ID: the box of the item whose tooltip tooltip_opened
# reads, the first Tooltip under bar widget ID in readDescendant's order,
# which descendantGeometry shares. A widget with several meters, such as
# vgs.sysmon, opens only the hovered meter's tooltip, and a Tooltip's
# anchor is its parent unless set (shell/Ui/overlay/Tooltip.qml).
tooltip_anchor_box() {
  ipc smoke descendantGeometry "$(bar_key)" "$1" | py_reply 'import json,sys
rows=json.load(sys.stdin)
tip=next((r for r in rows if r["type"] == "Tooltip"), None)
print(json.dumps(rows[tip["parent"]]["box"]) if tip is not None and tip["parent"] >= 0 else "none")'
}
scene_tooltips() { # MODE
  local id at
  warden_status calm warn
  for id in "${tooltip_widgets[@]}"; do
    at="$(widget_centre "$(ipc smoke instanceGeometry "$(bar_key)" "$id")")" || at=none
    if [[ $at == none ]]; then ok "$id draws no bar item in the sandbox"; continue; fi
    hover_widget "the pointer rests on $id" "$id" tooltip_anchor_box || continue
    expect_poll "the $id tooltip opens" true tooltip_opened "$id"
    take_posed "tooltips-$1-${id#vgs.}"
    park_pointer
    expect_poll "the $id tooltip closes" false tooltip_opened "$id"
  done
}

# The Agent Warden panel opened from its shield over a calm status and then
# a problem one, and the Updates window opened from its widget over the
# planted snapshot, with its System row expanded and then the pointer on
# a row. Nothing presses Refresh, so no check runs.
warden_panel_texts() { ipc smoke itemTexts panel vgs.agent-warden Panel; }
# The summary's cause title, which a tree from before vsys's status items
# draws in one line with its programs and a later tree as a row's title;
# under the quiet summary, the line that says vsys found nothing.
warden_panel_lines() {
  local line="$shots_vsys_title"
  [[ $warden_shot_vsys == memory ]] || line="vsys found no problems on this computer."
  warden_panel_texts | py_reply 'import json,sys; print(any(sys.argv[1] in t for t in json.load(sys.stdin)[0]))' "$line"
}
updates_window() {
  local rows
  rows="$(ipc smoke readInstance window vgs.updates rows)" || return
  [[ $rows != absent ]] && echo open || echo closed
}
updates_pending() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; print(json.load(sys.stdin).get("pending"))'; }
updates_checking() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; print(json.load(sys.stdin).get("checking"))'; }
shots_reboot_action() { ipc vgs.updates invoke status '' | py_reply 'import json,sys; v=json.load(sys.stdin).get("rebootNotice"); print(v.get("action", "unavailable") if isinstance(v,dict) else "unavailable")'; }
# updates_snapshot_plant: the updates snapshot fixture as the service's
# status cache, checked now, so the service runs no check while it is
# younger than the interval.
updates_snapshot_plant() {
  mkdir -p -- "$home/.local/state/vgshell/updates"
  python3 - "$checkout/scripts/smoke/fixtures/updates-status.json" "$home/.local/state/vgshell/updates/status.json" <<'PY' || fail "planting the updates snapshot failed"
import json, sys, time
doc = json.load(open(sys.argv[1]))
now = int(time.time() * 1000)
doc["checkedAt"] = now
for source in doc["sources"]:
    source["checkedAt"] = now
json.dump(doc, open(sys.argv[2], "w"))
PY
}
scene_panels() { # MODE
  warden_status calm warn
  bar_widget_reveal vgs.agent-warden || fail "the shield could not be revealed"
  click_in vgs:bar "$(bar_key)" vgs.agent-warden BarItem "Agent Warden" || fail "the click on the shield failed"
  expect_poll "the shield opens the warden's panel" True warden_panel_lines
  park_pointer
  take "panels-$1-warden-calm"
  warden_status holding-off danger
  take "panels-$1-warden-problem"
  hover_on "the pointer rests on the panel's Open vsys" panel vgs.agent-warden Button "Open vsys" && take_posed "panels-$1-warden-hover"
  park_pointer
  expect "the warden's panel hides" ok ipc shell hide panel vgs.agent-warden
  expect_poll "the warden's panel is gone" absent warden_panel_texts
  warden_status calm warn
  bar_widget_reveal vgs.updates || fail "the updates widget could not be revealed"
  click_centre "$(bar_key)" vgs.updates || fail "the click on the updates widget failed"
  expect_poll "the widget opens the Updates window" open updates_window
  park_pointer
  take "panels-$1-updates"
  click_in window:Updates window vgs.updates "$disclosure_row" System || fail "the click on the window's System row failed"
  park_pointer
  take "panels-$1-updates-open"
  # The open System row pushes VGS below the fold of a window at its cap
  # (OverlayState.windowRoom).
  [[ $(ipc smoke revealText window vgs.updates "$disclosure_row" VGS) =~ ^[0-9.]+$|^unscrolled$ ]] || fail "the window's VGS row was not revealed"
  hover_on "the pointer rests on the window's VGS row" window vgs.updates "$disclosure_row" VGS window:Updates && take_posed "panels-$1-updates-hover"
  park_pointer
  expect "the Updates window hides" ok ipc shell hide window vgs.updates
  expect_poll "the Updates window is gone" closed updates_window
  expect "the window started no check" False updates_checking
  scene_themes_panel "$1"
}

# warden-states, taken only when named: the Agent Warden panel opened from
# its shield over each state of vsys's status fixtures, then one
# notification card per level, on a tree from before vsys's status items
# (WardenLogic.js without LEVELS) and on one after. Each tree names its
# states its own way, so each row names both.
warden_shot_items=false
# A tree whose service counts vsys's summary causes in its state reads a
# calm or info status as warn under the stand-in vsys's one warning.
warden_shot_summary=false
# The stand-in vsys's summary: `memory`, its one memory warning, or
# `quiet`, a summary that finds nothing (warden_shot_vsys_put).
warden_shot_vsys=memory
warden_shot_vsys_put() { # memory|quiet
  local verdict='[]'
  [[ $1 == quiet ]] || verdict='[{"cause": "memory-high", "level": "warn", "subject": "/agents.slice", "title": "1 group is near the memory threshold", "processes": [{"pid": 4242, "name": "node"}, {"pid": 4243, "name": "bash"}], "open": []}]'
  printf '{"schema": "vsys.summary.v2", "time": 1, "verdict": %s, "meters": [], "errors": []}\n' "$verdict" >"$sandbox/vsys-summary.json.tmp" &&
    mv -f -- "$sandbox/vsys-summary.json.tmp" "$sandbox/vsys-summary.json" || fail "writing the stand-in vsys's $1 summary failed"
  warden_shot_vsys="$1"
}
warden_shot_want() { # AFTER BEFORE: the state the tree reads
  if "$warden_shot_summary" && [[ $warden_shot_vsys == memory && ( $1 == calm || $1 == info ) ]]; then echo warn
  elif "$warden_shot_items"; then echo "$1"; else echo "$2"; fi
}
# warden_shot_put NAME: status NAME written fresh, as warden_put writes
# it: a fixture's name, `not-json` for text no JSON reader takes, or
# `near-limit+leftover-idle`, near-limit's status with leftover-idle's
# item, orphans and leftover lanes added.
warden_shot_put() {
  if [[ $1 == not-json ]]; then
    printf 'not json\n' >"$warden_dir/status.tmp" && mv -f -- "$warden_dir/status.tmp" "$warden_dir/status.json"
    return
  fi
  [[ $1 == *+* ]] || { warden_put "$1" 0 >/dev/null; return; }
  python3 - "$warden_fixtures/status-${1%%+*}.json" "$warden_fixtures/status-${1#*+}.json" "$warden_dir" <<'PY2'
import json, os, sys, time
base, extra = (json.load(open(path)) for path in sys.argv[1:3])
orphans = [o["scope"] for o in extra["orphans"]]
base["items"] += extra["items"]
base["orphans"] += extra["orphans"]
base["lanes"] += [lane for lane in extra["lanes"] if lane["scope"] in orphans]
base["leftovers"] = extra["leftovers"]
base["time"] = int(time.time())
for event in base["events"]:
    event["time"] = base["time"]
tmp = os.path.join(sys.argv[3], "status.tmp.%d" % os.getpid())
json.dump(base, open(tmp, "w"))
os.replace(tmp, os.path.join(sys.argv[3], "status.json"))
PY2
}
# warden_shot_status NAME AFTER BEFORE: status NAME written, then read back
# as the tree's state.
warden_shot_status() {
  local want
  want="$(warden_shot_want "$2" "$3")"
  warden_shot_put "$1" || fail "writing the warden's $1 status failed"
  expect_poll "the warden reads its $1 status as $want" "$want" warden_detail_state
}
# warden_shot_notify MODE: the plugin's `notify` setting written into its
# plugins row; then the service reads it.
warden_shot_notify() {
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || fail "writing the warden's notify setting failed"
import json, os, sys
path, mode = sys.argv[1], sys.argv[2]
data = json.load(open(path))
rows = data.setdefault("plugins", [])
at = [i for i, r in enumerate(rows) if r == "vgs.agent-warden" or (isinstance(r, dict) and r.get("id") == "vgs.agent-warden")]
if not at:
    rows.append({"id": "vgs.agent-warden"})
    at = [len(rows) - 1]
row = rows[at[0]] if isinstance(rows[at[0]], dict) else {"id": "vgs.agent-warden"}
row["notify"] = mode
rows[at[0]] = row
json.dump(data, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
PY2
  expect_poll "the warden reads notify: $1" "\"$1\"" ipc smoke readInstance service vgs.agent-warden mode
}
# The Agent Warden cards on screen as `<count> <boxes>`.
warden_shot_cards() { ipc smoke layerItems vgs.notifications NotificationCard app | py_reply 'import json,sys
t = sys.stdin.read().strip()
rows = json.loads(t) if t.startswith("[") else []
boxes = [r[1] for r in rows if r[2].get("app") == "Agent Warden"]
print(len(boxes), json.dumps(boxes))'; }
# warden_shot_cards_settled LABEL: the warden's cards on screen, one or
# more, the same in two readings 0.3 s apart, so every notice one status
# sent is in and none moves; a low toast lasts 5 s
# (NotificationLogic.LOW_LIFETIME), so the readings stay short.
warden_shot_cards_settled() {
  local first second
  for _ in $(seq 1 40); do
    first="$(warden_shot_cards)" || first=""
    sleep 0.3
    second="$(warden_shot_cards)" || second=""
    [[ -n $first && $first == "$second" && $first != 0\ * ]] && { ok "$1"; return 0; }
  done
  fail "$1: the cards never settled: ${second:-unread}"
  return 1
}
warden_shot_open() { # LABEL
  bar_widget_reveal vgs.agent-warden || { fail "$1: the shield could not be revealed"; return 1; }
  click_in vgs:bar "$(bar_key)" vgs.agent-warden BarItem "Agent Warden" || { fail "$1: the click on the shield failed"; return 1; }
  expect_poll "$1: the shield opens the warden's panel" True warden_panel_lines
}
warden_shot_close() { # LABEL
  expect "$1: the warden's panel hides" ok ipc shell hide panel vgs.agent-warden
  expect_poll "$1: the warden's panel is gone" absent warden_panel_texts
}
scene_warden-states() { # MODE
  local mode="$1" row name fixture after before level notify
  ! tree_has shell/plugins/vgs.agent-warden/WardenLogic.js "var LEVELS" || warden_shot_items=true
  ! tree_has shell/plugins/vgs.agent-warden/WardenLogic.js "function withCauses" || warden_shot_summary=true
  warden_shot_notify off
  # NAME FIXTURE AFTER BEFORE VSYS: the shot's name, the status written,
  # the state each tree reads it as, and the stand-in vsys's summary, which
  # the service reads again at the new status.
  for row in "calm calm calm calm quiet" "info-only leftover-idle info look quiet" "warning-near-limit near-limit warn look memory" \
    "warning-leftover-busy leftover-busy warn look memory" "warning-plus-info near-limit+leftover-idle warn look memory" \
    "critical holding-off danger problem memory" "unreadable not-json not-checking not-checking memory"; do
    read -r name fixture after before vsys <<<"$row"
    [[ -z $warden_shots || ,$warden_shots, == *,$name,* ]] || continue
    warden_shot_vsys_put "$vsys"
    warden_shot_status "$fixture" "$after" "$before"
    warden_shot_open "$name" || continue
    park_pointer
    take "warden-states-$mode-$name"
    warden_shot_close "$name"
  done
  [[ -z $warden_shots || ,$warden_shots, == *,notice-* ]] || return 0
  notes_on "Warden notice shots"
  warden_shot_vsys_put memory
  # LEVEL FIXTURE AFTER BEFORE NOTIFY: the card's level, the status
  # written, the state each tree reads it as and the `notify` setting that
  # sends it.
  for row in "info reaped info problem everything" "warning near-limit warn look problems" "critical holding-off danger problem problems"; do
    read -r level fixture after before notify <<<"$row"
    [[ -z $warden_shots || ,$warden_shots, == *,notice-$level,* ]] || continue
    # A calm status holds no episode, so the next one opens fresh.
    warden_shot_status calm calm calm
    notes_clear "warden notice $level"
    warden_shot_notify "$notify"
    warden_shot_status "$fixture" "$after" "$before"
    warden_shot_cards_settled "the $level notice is on screen" || continue
    # A card keeps drawing while it shows, so shot() never sees two equal
    # frames before a low toast's 5 s end; its place has settled above,
    # so the last frame of a 1 s window is the card at rest.
    SHOT_SETTLE_S=1 take "warden-states-$mode-notice-$level"
  done
  warden_shot_status calm calm calm
  notes_off "Warden notice shots"
  warden_shot_notify off
}

# Capture's enablement and placement, `ENABLED PLACED` as listPlugins
# reads them, or `absent`.
capture_shot_state() { ipc shell listPlugins | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin)["plugins"] if p["id"]=="vgs.capture"]; print(*([r[0]["enabled"], r[0]["placed"]] if r else ["absent"]))'; }
capture_shot_known() { [[ $1 == "True True" || $1 == "True False" || $1 == "False True" || $1 == "False False" ]]; }
# capture_shot_set LABEL VERB ID VALUE: setPlugin<VERB> must answer ok;
# any other answer, a refusal among them, is LABEL's one failure and
# returns 1 so the scene ends before its next shot.
capture_shot_set() { # LABEL VERB ID VALUE
  local before="$failures"
  expect "$1" ok ipc shell "setPlugin$2" "$3" "$4"
  [[ $failures == "$before" ]]
}
# capture_shot_return FOUND: Capture back to FOUND, as capture_shot_state
# read it when the scene started. The core refuses to place or unplace a
# disabled widget (PluginLogic.placedRefusal), and enabling an unplaced
# one places it (PluginLogic.withEnabled), so placement is set while
# Capture is enabled and an off Capture is turned off last.
capture_shot_return() { # FOUND
  local enabled="${1% *}" placed="${1#* }" now
  now="$(capture_shot_state)" || { fail "Capture's state is unreadable at its scene's end: $now"; return; }
  [[ $now != "$1" ]] || return 0
  if [[ ${now% *} == False ]]; then
    capture_shot_set "Capture enables to return to its found state" Enabled vgs.capture true || return 0
    expect_poll "Capture is built to return to its found state" True record_exists vgs.capture
  fi
  expect "Capture's widget returns to its found placement" ok ipc shell setPluginPlaced vgs.capture "${placed,,}"
  if [[ $enabled == False ]]; then
    expect "Capture returns to off" ok ipc shell setPluginEnabled vgs.capture false
    expect_poll "Capture's workers end as it returns to off" False record_exists vgs.capture
  fi
  expect_poll "Capture reads as its scene found it" "$1" capture_shot_state
}

# Capture's idle widget, options window in each mode and Settings page
# Recording section.
# No action or recorder is started.
scene_capture() { # MODE
  local found
  found="$(capture_shot_state)" || found="unreadable: $found"
  capture_shot_known "$found" || { fail "Capture's state is unreadable before its scene: $found"; return; }
  capture_shot_set "Capture is placed for its widget image" Placed vgs.capture true || { capture_shot_return "$found"; return; }
  expect_poll "Capture's widget is built for its image" false ipc smoke readInstance "$(bar_key)" vgs.capture recording
  park_pointer
  take "capture-$1-widget"
  click_centre "$(bar_key)" vgs.capture || fail "opening Capture from its widget failed"
  expect_poll "Capture opens its options window" false ipc smoke readDescendant window vgs.capture Options recording
  expect_poll "Capture's options window has the keyboard" "[\"$shell_class\", \"Capture\"]" active_window
  park_pointer
  take "capture-$1-options"
  # Record and Text, chosen on the mode switch by keys.
  type_keys -M shift -k Tab -m shift || fail "the first Shift+Tab to Capture's tiles failed"
  type_keys -M shift -k Tab -m shift || fail "the second Shift+Tab to Capture's mode switch failed"
  expect_poll "Shift+Tab reaches Capture's mode switch" true ipc smoke readShownDescendant window vgs.capture Tabs activeFocus
  type_keys -k Right || fail "Right to Capture's Record failed"
  expect_poll "Capture shows its Record options" 1 ipc smoke readShownDescendant window vgs.capture Tabs currentIndex
  park_pointer
  take "capture-$1-options-record"
  type_keys -k Right || fail "Right to Capture's Text failed"
  expect_poll "Capture shows its Text options" 2 ipc smoke readShownDescendant window vgs.capture Tabs currentIndex
  park_pointer
  take "capture-$1-options-text"
  expect "Capture's options window hides" ok ipc shell hide window vgs.capture
  expect "the Settings window opens for the Capture page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Capture page" 1 settings_count
  expect "the window opens the Capture page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.capture
  expect_poll "the Capture page is shown" '"vgs.capture"' settings_page
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Capture page shows Settings" 0 settings_tab
  jarvis_anchor_shot "capture-settings-$1-recording" SectionHeader Recording
  settings_close
  capture_shot_return "$found"
}

# Remote desktop over stand-ins of its own, built as the remote-desktop
# smoke row builds its: `gliff`, a `gliff-server` session from 192.0.2.10
# raised by one grim frame, and SSH off, as the fakes' systemctl answers
# for sshd.service. Shots: the indicator, its tooltip, System Settings ›
# Remote desktop and the plugin's Settings tab while the session runs, the
# bar idle and the pane with nobody viewing once it ended, then Settings
# with hosting off while the core reads pending-restart. No gliff runs;
# the session ends and the plugin is turned off after.
rd_shot_set() {
  python3 - "$home/.config/vgshell/shell.json" "$1" "$2" <<'PY'
import json, os, sys
path, key, value = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
d = json.load(open(path))
row = next(p for p in d["plugins"] if p["id"] == "vgs.remote-desktop")
row[key] = value
json.dump(d, open(path + ".next", "w"))
os.replace(path + ".next", path)
PY
  expect "the shell reads the remote desktop $1 change" ok ipc shell reloadConfig
  expect_poll "the shell has read the remote desktop $1 change" true ipc smoke configSettled
}
# rd_shot_page NAME: the Settings window on Remote desktop's Settings tab.
rd_shot_page() {
  expect "the Settings window opens for $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for $1" 1 settings_count
  expect "the window opens the Remote desktop page for $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.remote-desktop
  expect_poll "the Remote desktop page is shown for $1" '"vgs.remote-desktop"' settings_page
  settings_tab_click Settings || fail "the click on the Settings tab failed for $1"
  expect_poll "the Remote desktop page shows Settings for $1" 0 settings_tab
  take "$1"
  settings_close
}
scene_remote-desktop() { # MODE
  local dir="$sandbox/remote-desktop-shots" python pid
  python="$(command -v python3)" || { fail "remote desktop shots: python3 is unavailable"; return; }
  mkdir -p -- "$dir" "$home/.ssh"
  printf 'Host px13\n  HostName 192.0.2.10\nHost jarvis\n  HostName 192.0.2.20\n' >"$home/.ssh/config"
  printf 'px13 ssh-ed25519 AAAA\njarvis ssh-ed25519 AAAA\n' >"$home/.ssh/known_hosts"
  printf '#!/usr/bin/env bash\n[[ ${1:-} == --version ]] && echo "gliff 0.4.1"\n' >"$shim/gliff"
  printf '#!%s\nimport time\nwhile True: time.sleep(3600)\n' "$python" >"$shim/gliff-server"
  chmod 755 "$shim/gliff" "$shim/gliff-server"
  if devices_ready remote-desktop; then
    device_reply systemctl 3 "" is-active --quiet sshd.service
    device_reply systemctl 0 loaded show --property=LoadState --value sshd.service
  fi
  rescan "a rescan after the remote desktop stand-ins answers ok"
  expect "enabling Remote desktop for its shots is allowed" ok ipc shell setPluginEnabled vgs.remote-desktop true
  expect_poll "the Remote desktop service is built" True record_exists vgs.remote-desktop
  expect "Remote desktop is placed for its widget" ok ipc shell setPluginPlaced vgs.remote-desktop true
  expect_poll "idle, the indicator is hidden" false ipc smoke readInstance "$(bar_key)" vgs.remote-desktop shown
  spawn "$dir/server.log" env SSH_CONNECTION='192.0.2.10 52814 192.0.2.2 22' "$shim/gliff-server"
  pid="$spawn_pid"
  shot_grim "$SHOT_SOCKET" "$rt_dir" -t ppm "$dir/frame.ppm" 2>>"$sandbox/grim.log" || fail "the remote desktop capture frame failed"
  expect_poll "a session shows the indicator" true ipc smoke readInstance "$(bar_key)" vgs.remote-desktop shown
  take "remote-desktop-$1-bar-connected"
  if hover_widget "the pointer rests on the remote desktop indicator" vgs.remote-desktop; then
    expect_poll "the remote desktop tooltip opens" true tooltip_opened vgs.remote-desktop
    take_posed "remote-desktop-$1-bar-tooltip"
  fi
  park_pointer
  expect "System Settings opens Remote desktop" ok ipc shell summon window vgs.system '{"pane":"vgs.remote-desktop"}'
  expect_poll "System Settings mounts Remote desktop" '["vgs.remote-desktop"]' window_panes
  take "remote-desktop-$1-pane"
  expect "System Settings closes after Remote desktop" ok ipc shell hide window vgs.system
  rd_shot_page "remote-desktop-$1-settings"
  kill -TERM -- "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  # Idle draws nothing, so the bar reads as it did before the session.
  expect_poll "the indicator clears after the session ends" false ipc smoke readInstance "$(bar_key)" vgs.remote-desktop shown
  take "remote-desktop-$1-bar-idle"
  expect "System Settings opens Remote desktop with nobody viewing" ok ipc shell summon window vgs.system '{"pane":"vgs.remote-desktop"}'
  expect_poll "System Settings mounts Remote desktop with nobody viewing" '["vgs.remote-desktop"]' window_panes
  take "remote-desktop-$1-pane-idle"
  expect "System Settings closes with nobody viewing" ok ipc shell hide window vgs.system
  rd_shot_set hosting false
  expect_poll "hosting off reads pending-restart" '"pending-restart"' ipc smoke readInstance service vgs.remote-desktop permission
  rd_shot_page "remote-desktop-$1-settings-hosting-off"
  rd_shot_set hosting true
  expect "disabling Remote desktop after its shots is allowed" ok ipc shell setPluginEnabled vgs.remote-desktop false
  rm -f -- "${shim:?}/gliff" "${shim:?}/gliff-server"
  rm -rf -- "${home:?}/.ssh"
  device_reply_clear systemctl
}

# capture_notice_end STATE CAPTURE_FOUND NOTES_FOUND: the notification
# scene's teardown, run however the scene ended once its tools were
# swapped in. Capture stops over its confined tools before they leave
# PATH, then returns to CAPTURE_FOUND and Notifications to NOTES_FOUND.
capture_notice_end() { # STATE CAPTURE_FOUND NOTES_FOUND
  local tool result
  expect "Capture stops after its notification scene" ok ipc shell setPluginEnabled vgs.capture false
  expect_poll "Capture releases its notification scene workers" False record_exists vgs.capture
  if result="$(notes dismiss-all)"; then
    case $result in ok|none) ;; *) fail "dismissing scene notifications answered $result" ;; esac
  else
    fail "scene notifications could not close"
  fi
  expect "scene history is cleared" ok notes clear-history
  for tool in grim slurp tesseract wl-copy gpu-screen-recorder ffmpeg pw-dump; do
    rm -- "$shim/$tool"
    if [[ -e $1/shims/$tool ]]; then mv -- "$1/shims/$tool" "$shim/$tool"; fi
  done
  if [[ $3 == False ]]; then
    expect "Notifications returns to off after Capture's notification scene" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "the notification service ends after Capture's notification scene" False record_exists vgs.notifications
  fi
  capture_shot_return "$2"
}

# The toast lives in Layers, so the instance popup reader cannot find its
# menu. Read the Menu's own focus and selection before sending any keys.
capture_notice_menu() { # focus | index
  ipc smoke layerItems vgs.notifications Menu objectName,opened,surface.scope.activeFocus,currentIndex | py_reply 'import json,sys
menu=next((v for _, _, v in json.load(sys.stdin) if v["objectName"] == "notificationOverflowMenu"
           and v["opened"] and v.get("surface.scope.activeFocus")), None)
print("absent" if menu is None else "ready" if sys.argv[1] == "focus" else menu["currentIndex"])' "$1"
}

capture_notice_dismiss() { # EXPECTED_PILLS
  if [[ $1 != *'"Show"'* ]]; then
    click_item vgs:layer vgs.notifications PillButton text Dismiss
    return
  fi
  click_item vgs:layer vgs.notifications PillButton text "…" || return 1
  shots_baseline_safety expect_poll "the screenshot action menu holds the keys" ready capture_notice_menu focus
  [[ $(capture_notice_menu focus) == ready ]] && type_keys d || return 1
  # Show and Dismiss are the two entries. Typeahead selects Dismiss.
  shots_baseline_safety expect_poll "the screenshot action menu selects Dismiss" 1 capture_notice_menu index
  [[ $(capture_notice_menu index) == 1 ]] && type_keys -k Return
}

# The shipped Capture producer, with the existing confined tool fixture.
# --rev exports only product sources; this scene and its readers stay current.
scene_capture-notifications() { # MODE
  local mode="$1" real_grim state tool sequence index label program pair expected expected_pills path at result notify_before held_before capture_found notes_found
  local archived_diagnostic=false
  local -a labels=()
  # A standalone archive can reproduce the old one-shot sender. A baseline
  # pair checks the same live actions on both archived product trees.
  if [[ -n $rev && -z $baseline_side ]]; then archived_diagnostic=true; fi
  expected_pills="$(python3 -c 'import json,sys
schema = json.load(open(sys.argv[1]))["schema"]
pills = ["Open", "Edit"]
if "browser" not in schema:
    pills.append("Show")
print(json.dumps(pills + ["Dismiss"]))' "$tree/shell/plugins/vgs.capture/manifest.json")" || {
    fail "Capture's manifest schema is unreadable in its notification scene"
    return
  }
  state="$sandbox/capture-notifications-$mode"
  capture_found="$(capture_shot_state)" || capture_found="unreadable: $capture_found"
  capture_shot_known "$capture_found" || { fail "Capture's state is unreadable before its notification scene: $capture_found"; return; }
  notes_found="$(plugin_enabled vgs.notifications)" || notes_found="unreadable: $notes_found"
  [[ $notes_found == True || $notes_found == False ]] || { fail "vgs.notifications' enablement is unreadable before Capture's notification scene: $notes_found"; return; }
  real_grim="$(command -v grim)" || { fail "Capture's nested grim is missing"; return; }
  capture_shot_set "Capture stops before its notification fixture" Enabled vgs.capture false || { capture_shot_return "$capture_found"; return; }
  expect_poll "Capture releases its earlier workers" False record_exists vgs.capture
  mkdir -p -- "$state/shims"
  python3 - "$checkout/scripts/test-capture.py" "$state" "$real_grim" "$nested_socket" "$rt_dir" <<'PY'
import importlib.util,sys
source,state,grim,display,runtime=sys.argv[1:]
spec=importlib.util.spec_from_file_location("capture_fixture",source)
module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
module.plant(module.Path(state),{"real":{"grim":grim},"display":display,"runtime":runtime,"clipboardHold":True})
PY
  for tool in grim slurp tesseract wl-copy gpu-screen-recorder ffmpeg pw-dump; do
    if [[ -e $shim/$tool ]]; then mv -- "$shim/$tool" "$state/shims/$tool"; fi
    ln -s -- "$state/bin/$tool" "$shim/$tool"
  done
  source "$checkout/scripts/smoke/fixtures/capture/notifications.sh"
  capture_notice_tools "$state"
  capture_shot_set "notifications enable for Capture's live actions" Enabled vgs.notifications true || { capture_notice_end "$state" "$capture_found" "$notes_found"; return; }
  expect_poll "the notification service is built" True record_exists vgs.notifications
  capture_shot_set "Capture enables over its confined tools" Enabled vgs.capture true || { capture_notice_end "$state" "$capture_found" "$notes_found"; return; }
  expect_poll "Capture's fixture service is built" True record_exists vgs.capture
  for tool in viewer editor; do
    expect "Capture uses its $tool stand-in" ok ipc vgs.capture invoke setting "$(python3 -c 'import json,sys; print(json.dumps({"key":sys.argv[1],"value":sys.argv[2]}))' "$tool" "$capture_open/$tool %f")"
  done
  expect "Capture's editor receives the existing editor argument pattern" ok ipc vgs.capture invoke setting "$(python3 -c 'import json,sys; print(json.dumps({"key":"editor","value":sys.argv[1]+" --filename %f --output-filename %f"}))' "$capture_open/editor")"
  expect "capture notifications are not silenced" off notes silence off
  expect "capture notification sounds are off" off notes sound off
  capture_notice_monitor "$state/notification-bus.log"
  expect_poll "the private notification observer is ready" True capture_notice_monitor_ready
  expected='[]'
  for sequence in open-first edit-first; do
    result="$(notes dismiss-all)" || { fail "earlier fixture notifications could not close"; break; }
    case $result in ok|none) ;; *) fail "dismissing earlier fixture notifications answered $result"; break ;; esac
    expect "earlier fixture history clears" ok notes clear-history
    notify_before="$(capture_notice_notify_count)"
    held_before="$(capture_notice_held)"
    expect "the $sequence screenshot starts" ok ipc vgs.capture invoke screenshot ''
    expect_poll "the $sequence screenshot finishes" '"idle"' ipc smoke readInstance service vgs.capture phase
    capture_notice_has_pair() {
      local pair
      pair="$(capture_notice_pair)" || return
      [[ $pair != null ]] && echo True || echo False
    }
    expect_poll "the $sequence screenshot has a real key and id" True capture_notice_has_pair
    pair="$(capture_notice_pair)"
    capture_notice_id="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])[1])' "$pair")"
    expect_poll "$sequence accepts one producer Notify request" "$((notify_before + 1))" capture_notice_notify_count
    path="$(ipc smoke readInstance service vgs.capture lastPath | py_reply 'import json,sys; print(json.load(sys.stdin))')"
    at="$(card_centre "Screenshot saved")" || at=""
    [[ -n $at ]] || { fail "the Screenshot saved card is missing"; break; }
    # shellcheck disable=SC2086
    hover $at || fail "the pointer did not reach the screenshot card"
    expect_poll "the screenshot card is hovered" True card_hovered "Screenshot saved"
    expect_poll "the screenshot offers its actions" "$expected_pills" capture_notice_pills
    capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-initial" "$pair" "$(capture_notice_pills)" "$(capture_notice_calls)"
    take_posed "capture-notifications-$mode-$sequence-initial"
    index=0
    if [[ $sequence == open-first ]]; then labels=(Open Open Edit Edit Open); else labels=(Edit Open Edit); fi
    for label in "${labels[@]}"; do
      index=$((index + 1))
      [[ $label != Edit ]] && program=viewer || program=editor
      expected="$(capture_notice_expect_call "$expected" "$program" "$path")"
      click_item vgs:layer vgs.notifications PillButton text "$label" || { fail "the $label pill was not clicked"; break; }
      expect_poll "$sequence $index: exactly one ordered $label argv is delivered" "$expected" capture_notice_calls
      result="$(capture_notice_pair)"
      capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-$index-$label" "$result" "$(capture_notice_pills)" "$(capture_notice_calls)"
      if [[ $archived_diagnostic == true ]]; then
        expect_poll "before failure: the first action loses that live key/id" null capture_notice_pair
        capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-before-failure" "$(capture_notice_pair)" "$(capture_notice_pills)" "$(capture_notice_calls)"
        take_posed "capture-notifications-$mode-$sequence-after-first"
        printf 'capture-notifications: before-failure key-id=%s action=%s calls=%s\n' "$pair" "$label" "$(capture_notice_calls)"
        break
      fi
      expect "$sequence $index: the same key and real id remain" "$pair" capture_notice_pair
      expect "$sequence $index: no replacement Notify is sent" "$((notify_before + 1))" capture_notice_notify_count
      expect "$sequence $index: no close signal is emitted" 0 capture_notice_closed_count
      expect "$sequence $index: the notification remains held" "$((held_before + 1))" capture_notice_held
      expect "$sequence $index: the same actions remain" "$expected_pills" capture_notice_pills
      # A repeated click can draw identical pixels; ordered logs prove that
      # delivery. Capture the first action and each changed action pose.
      if [[ $index == 1 || $index == 3 || ( $sequence == edit-first && $index == 2 ) || $index == 5 ]]; then
        take_posed "capture-notifications-$mode-$sequence-$index-${label,,}"
      fi
    done
    if [[ $archived_diagnostic == false ]]; then
      capture_notice_dismiss "$expected_pills" || fail "Dismiss was not clicked"
      expect_poll "Dismiss removes the screenshot's live identity" null capture_notice_pair
      expect "Dismiss launches no viewer or editor" "$expected" capture_notice_calls
      expect_poll "Dismiss closes the original sender id once" 1 capture_notice_closed_count
      expect_poll "Dismiss releases the held notification" "$held_before" capture_notice_held
      expect_poll "Dismiss removes the rendered screenshot card" null capture_notice_pills
      capture_notice_record "$SHOT_DIR/capture-notifications-$mode.jsonl" "$sequence-dismissed" "$(capture_notice_pair)" "$(capture_notice_pills)" "$(capture_notice_calls)"
      take_posed "capture-notifications-$mode-$sequence-dismissed"
    fi
  done
  capture_notice_end "$state" "$capture_found" "$notes_found"
}

# AI Usage's dropdown from its widget, at rest, then scrolled halfway down
# its body, where both dividers show.
usage_shot_rows() { ipc smoke readInstance panel vgs.ai-usage rows | py_reply 'import json,sys; r=json.load(sys.stdin); print(isinstance(r,list) and len(r) >= 3)'; }
# The open panel's reset calendar: whether every day it lists holds an
# account, and a click on its button, which draws no text and is found by
# its label.
usage_shot_calendar() { ipc smoke readInstance panel vgs.ai-usage calendar | py_reply 'import json,sys; d=json.load(sys.stdin); print(isinstance(d,list) and len(d) > 0 and all(len(day["accounts"]) > 0 for day in d))'; }
usage_shot_calendar_click() {
  local at x y
  at="$(centre_of "$(ipc smoke labelledGeometry panel vgs.ai-usage IconButton "Reset calendar")")" && [[ $at != none ]] || return 1
  read -r x y <<<"$at"
  hover "$((x + 1))" "$y" && click "$x" "$y"
}
scene_ai-usage() { # MODE
  local at y
  expect "enabling AI Usage for its dropdown is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
  expect "AI Usage's widget is placed" ok ipc shell setPluginPlaced vgs.ai-usage true
  expect_poll "AI Usage's widget shows" true ipc smoke readInstance "$(bar_key)" vgs.ai-usage visible
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage from its widget failed"
  expect_poll "the widget opens its panel over its accounts" True usage_shot_rows
  park_pointer
  take "ai-usage-$1-panel"
  # The reset calendar, opened and closed again by a click on its button.
  usage_shot_calendar_click || fail "the click that opens the reset calendar failed"
  expect_poll "the reset calendar opens" true ipc smoke readInstance panel vgs.ai-usage calendarOpen
  expect_poll "the reset calendar lists its days" True usage_shot_calendar
  park_pointer
  take "ai-usage-$1-calendar"
  usage_shot_calendar_click || fail "the click that closes the reset calendar failed"
  expect_poll "the reset calendar closes" false ipc smoke readInstance panel vgs.ai-usage calendarOpen
  park_pointer
  at="$(ipc smoke scrollTo panel vgs.ai-usage 0)" || at=""
  if y="$(python3 -c 'import json,sys; _, content, view = json.loads(sys.argv[1]); print(int(content - view)) if content - view > 2 else sys.exit(1)' "$at" 2>/dev/null)"; then
    ipc smoke scrollTo panel vgs.ai-usage "$y" >/dev/null || fail "the AI Usage panel did not scroll"
    take "ai-usage-$1-panel-scrolled"
    ipc smoke descendantGeometry panel vgs.ai-usage >"$out/ai-usage-$1-items.json"
  else
    fail "the AI Usage panel does not scroll: $at"
  fi
  expect "AI Usage's panel hides" ok ipc shell hide panel vgs.ai-usage
  expect_poll "AI Usage's panel is gone" absent ipc smoke readInstance panel vgs.ai-usage rows
}

# AI Usage's Hidden accounts set to IDS, a JSON list of account ids.
usage_shot_hidden() { # IDS
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || return 1
import json, os, sys
path, ids = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.ai-usage"), None)
if row is None:
    row = {"id": "vgs.ai-usage"}
    rows.append(row)
row["hidden"] = [{"name": str(n + 1), "account": i} for n, i in enumerate(json.loads(ids))]
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY2
  expect "AI Usage's hidden accounts reload" ok ipc shell reloadConfig
}
# AI Usage's View setting set to VIEW, or left to its default when VIEW
# is empty.
usage_shot_view() { # VIEW
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || return 1
import json, os, sys
path, view = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.ai-usage"), None)
if row is None:
    row = {"id": "vgs.ai-usage"}
    rows.append(row)
if view:
    row["view"] = view
else:
    row.pop("view", None)
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY2
  expect "AI Usage's view reloads" ok ipc shell reloadConfig
}
usage_shot_open() { # LABEL
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage $1 failed"
  expect_poll "the widget opens its panel $1" True usage_shot_rows
  park_pointer
}
usage_shot_close() { # LABEL
  expect "AI Usage's panel $1 hides" ok ipc shell hide panel vgs.ai-usage
  expect_poll "AI Usage's panel $1 is gone" absent ipc smoke readInstance panel vgs.ai-usage rows
}
# AI Usage's dropdown over every account, then with the planted Claude
# Code accounts, one at its full weekly limit and one with no figures, as
# its only Claude Code cards.
scene_ai-usage-states() { # MODE
  local others
  usage_shot_open "over every account"
  take "ai-usage-states-$1-order"
  usage_shot_close "over every account"
  others="$(ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys; print(json.dumps([a["id"] for a in json.load(sys.stdin)["accounts"] if a["provider"] == "claude" and a["id"] not in ("claude-full", "claude-limited")]))')" \
    || fail "the other Claude Code accounts could not be read"
  usage_shot_hidden "$others"
  usage_shot_open "over the planted states"
  take "ai-usage-states-$1-panel"
  usage_shot_close "over the planted states"
  usage_shot_hidden '[]'
}

# AI Usage's dropdown over the Claude Code account whose sign-in file the
# helper cannot read and the Codex account, the others hidden; then with
# its reset calendar open. Where the tree draws a card's More actions, Tab
# then takes the keys to the first card's, Enter opens its menu, typing h
# highlights Hide wherever the menu lists it, and Enter hides that account,
# which moves the keys to the Codex card's. A
# tree without More actions has its dropdown and calendar shots alone.
# Last, the dropdown in Compact view over the cards left.
usage_shot_menu_open() { if [[ $(ipc smoke popupItemGeometry panel vgs.ai-usage "" "" MenuItem Hide) == \[* ]]; then echo open; else echo closed; fi; }
# Whether the open menu's window holds the keys, which can follow its open.
usage_shot_menu_keys() { ipc smoke popupFocus panel vgs.ai-usage | py_reply 'import sys; print(sys.stdin.read().strip().startswith("["))'; }
# usage_shot_tab_to_more: Tab until the keys are on a More actions, up to
# 20 presses, each waiting up to 1 s for the focused item's reading to move.
usage_shot_tab_to_more() {
  local want='["IconButton","More actions"]' at before
  at="$(ipc smoke activeFocusItem panel vgs.ai-usage)" || at=unreadable
  for _ in $(seq 1 20); do
    [[ $at == "$want" ]] && return 0
    before="$at"
    type_keys -k Tab || return 1
    for _ in $(seq 1 10); do
      at="$(ipc smoke activeFocusItem panel vgs.ai-usage)" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
  [[ $at == "$want" ]]
}
scene_ai-usage-hide() { # MODE
  local others
  others="$(ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys; print(json.dumps([a["id"] for a in json.load(sys.stdin)["accounts"] if a["state"] != "failed" and not (a["provider"] == "codex" and a["state"] == "ok")]))')" \
    || fail "the accounts to hide could not be read"
  usage_shot_hidden "$others"
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage over the unreadable sign-in failed"
  expect_poll "the dropdown draws the unreadable sign-in's card and the Codex card" '[["claude", "failed"], ["codex", "ok"]]' usage_shot_cards
  park_pointer
  take "ai-usage-hide-$1-panel"
  usage_shot_calendar_click || fail "the click that opens the reset calendar failed"
  expect_poll "the reset calendar opens" true ipc smoke readInstance panel vgs.ai-usage calendarOpen
  expect_poll "the reset calendar lists its days" True usage_shot_calendar
  park_pointer
  take "ai-usage-hide-$1-calendar"
  # The size each mark, on the cards and in the calendar, loaded at
  # beside its box, so the shots' sharpness reads against it.
  ipc smoke images panel vgs.ai-usage >"$SHOT_DIR/ai-usage-hide-$1-images.json" || fail "the dropdown's images are unreadable"
  usage_shot_calendar_click || fail "the click that closes the reset calendar failed"
  expect_poll "the reset calendar closes" false ipc smoke readInstance panel vgs.ai-usage calendarOpen
  park_pointer
  if [[ $(ipc smoke labelledGeometry panel vgs.ai-usage IconButton "More actions") == \[* ]]; then
    usage_shot_tab_to_more || fail "Tab never reached More actions"
    expect_poll "More actions shows its focus ring" '["IconButton","More actions",true,true,true]' ipc smoke focused panel vgs.ai-usage
    # A posed shot: a plain one clears the ring it shows.
    take_posed "ai-usage-hide-$1-focus"
    type_keys -k Return || fail "Enter on More actions failed"
    expect_poll "Enter on More actions opens the card's menu" open usage_shot_menu_open
    take_posed "ai-usage-hide-$1-menu"
    expect_poll "the card's menu holds the keys" True usage_shot_menu_keys
    type_keys h || fail "typing h to highlight Hide failed"
    type_keys -k Return || fail "Enter on Hide failed"
    expect_poll "Hide takes the unreadable sign-in's card away" '[["codex", "ok"]]' usage_shot_cards
    expect_poll "Hide moves the keys to the Codex card's More actions" '["IconButton","More actions",true,true,true]' ipc smoke focused panel vgs.ai-usage
    take_posed "ai-usage-hide-$1-hidden"
  fi
  usage_shot_close "over the unreadable sign-in"
  usage_shot_view compact
  click_centre "$(bar_key)" vgs.ai-usage || fail "opening AI Usage in Compact view failed"
  expect_poll "the dropdown draws Compact view" false ipc smoke readInstance panel vgs.ai-usage fullView
  park_pointer
  take "ai-usage-hide-$1-compact"
  usage_shot_close "in Compact view"
  usage_shot_view ""
  usage_shot_hidden '[]'
}
usage_shot_cards() { ipc smoke readInstance panel vgs.ai-usage rows | py_reply 'import json,sys; print(json.dumps([[r["provider"], r["state"]] for r in json.load(sys.stdin)]))'; }

# The widget chooser as the empty bar's menu summons it, at the left of
# the first output, with its three row states near the top of the list:
# the widget-only Tick fixture on the bar, AI Usage, a
# plugin with other kinds, on and off the bar, and Displays, a plugin with
# other kinds whose requirements are all optional, so turning it on
# raises no notice, turned off; its link turns it on and puts its widget
# on the bar, so its row then shows its Switch on. The sandbox leaves every other
# first-party plugin off, so rows below Displays show the link too and
# each click finds its control inside its plugin's row. The chooser's title and
# controls follow the tree: a tree from before Manage widgets titles it
# Add widget and ends each row in a Button, Add for an unplaced widget and
# Settings for a plugin that is off. The probe is this checkout's, so its
# chooserRows reads no row of such a tree. The saved configuration comes
# back after the shots.
scene_add-widget() { # MODE
  local saved="$sandbox/add-widget-scene-$1.json" x y rect key bar section title="Add widget" switches=false
  if tree_has shell/plugins/vgs.bar/AddWidget.qml '"Enable plugin"'; then title="Manage widgets"; switches=true; fi
  cp -- "$home/.config/vgshell/shell.json" "$saved"
  expect "Tick is on for the chooser" ok ipc shell setPluginEnabled acme.tick true
  expect "Tick is on the bar for the chooser" ok ipc shell setPluginPlaced acme.tick true
  expect "AI Usage is on for the chooser" ok ipc shell setPluginEnabled vgs.ai-usage true
  expect "AI Usage is off the bar for the chooser" ok ipc shell setPluginPlaced vgs.ai-usage false
  expect "Displays is off for the chooser" ok ipc shell setPluginEnabled vgs.displays false
  expect "the chooser summons" ok ipc shell summon window vgs.bar "{\"screen\":\"$(first_name)\",\"x\":40}"
  expect_poll "the chooser is a Bar window" 1 window_count Bar
  take "add-widget-$1-open"
  # The rows' readings beside the shot: each row's action, control,
  # height and whether a line elides.
  ipc smoke chooserRows >"$SHOT_DIR/add-widget-$1-rows.json" || fail "the chooser's rows are unreadable"
  # The keyboard follows the pointer, which a plain shot parks off the
  # window, so the key shot keeps the pointer on the title it clicked.
  if read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the chooser holds the keyboard" true ipc smoke activeFocusIn window vgs.bar
    type_keys -k Down || fail "Down in the chooser failed"
    take_posed "add-widget-$1-key"
  else
    fail "the click on the chooser's title failed"
  fi
  # AI Usage's control, then Displays'. After each click the pointer
  # rests on the title, inside the window, so the window keeps the
  # keyboard and the control shows no hover.
  x=""
  if [[ $switches == true ]]; then
    rect="$(ipc smoke scopedWindowGeometry window vgs.bar ContentRow "AI Usage" Switch "")" || rect=""
  else
    rect="$(ipc smoke scopedWindowGeometry window vgs.bar ContentRow "AI Usage" Button Add)" || rect=""
  fi
  [[ $rect == \[* ]] && read -r x y < <(at_centre window:Bar "$rect") || x=""
  if [[ ${x:-} =~ ^[0-9]+$ ]] && hover "$((x - 1))" "$y" && click "$x" "$y" \
    && read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$x" "$y"; then
    take_posed "add-widget-$1-add"
  else
    fail "the click on AI Usage's control failed"
  fi
  # Displays can sit partly below the scroll viewport in the open window.
  local shown display_control=(Button Settings)
  if [[ $switches == true ]]; then display_control=(RowAction "Enable plugin"); fi
  if ! shown="$(ipc smoke revealScopedText window vgs.bar ContentRow Displays "${display_control[@]}")" \
    || [[ ! $shown =~ ^[0-9]+([.][0-9]+)?$ ]]; then
    fail "the chooser could not reveal Displays' control (${shown:-unreadable})"
  elif rect="$(ipc smoke scopedWindowGeometry window vgs.bar ContentRow Displays "${display_control[@]}")" \
    && [[ $rect == \[* ]] && read -r x y < <(at_centre window:Bar "$rect") \
    && [[ $x =~ ^[0-9]+$ ]] && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    if [[ $switches == true ]]; then
      expect_poll "Enable plugin turns Displays on and puts it on the bar" '"remove"' add_widget_shot_action vgs.displays
      read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$x" "$y" || fail "the pointer did not return to the chooser's title"
      take_posed "add-widget-$1-enable"
    else
      expect_poll "Settings opens the Plugins window" 1 window_count Plugins
      take "add-widget-$1-enable"
      expect "the Plugins window hides" ok ipc shell hide window vgs.settings
      expect_poll "the Plugins window is gone" 0 window_count Plugins
    fi
  else
    fail "the click on Displays' control failed"
  fi
  # The chooser dragged taller than it opened, by the room under it less
  # 40 px; the compositor may move it while it resizes.
  local address width height
  if read -r address width height < <(python3 - "$(window_of Bar address size at)" "$(hypr -j monitors)" <<'PY'
import json,sys
w,m=sys.argv[1],json.loads(sys.argv[2])
if not w.startswith("[") or not m: print("none 0 0"); raise SystemExit
a,s,at=json.loads(w)
monitor = m[0]
height_px = monitor["width"] if monitor["transform"] % 2 else monitor["height"]
logical_height = round(height_px / monitor["scale"])
print(a, s[0], logical_height - (at[1] - monitor["y"]) - 40)
PY
  ) && [[ $address == 0x* ]]; then
    expect "the chooser is dragged taller" ok hypr dispatch "hl.dsp.window.resize({ x = $width, y = $height, relative = false, window = \"address:$address\" })"
    expect_poll "the chooser takes the dragged height" "[[$width, $height]]" window_of Bar size
    take "add-widget-$1-stretched"
  else
    fail "the chooser's window is unreadable for the stretch"
  fi
  # The list at its end, where the rows the open shots leave below the
  # fold show. End moves to the last row's control, as a keyboard user
  # reaches it; the plain shot clears the ring that draws. The stretched
  # shot parked the pointer off the window, so the title click gives the
  # keyboard back first.
  if read -r x y < <(window_point window:Bar window vgs.bar Label "$title") && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the stretched chooser holds the keyboard" true ipc smoke activeFocusIn window vgs.bar
    type_keys -k End || fail "End in the chooser failed"
    expect_poll "End brings the chooser's last row into view" true add_widget_shot_pane lastRowVisible
    expect_poll "the chooser's list holds still" same nl_settled add_widget_shot_pane contentY
    take "add-widget-$1-end"
  else
    fail "the click on the stretched chooser's title failed"
  fi
  expect "the chooser hides" ok ipc shell hide window vgs.bar
  expect_poll "the chooser is gone" 0 window_count Bar
  # The empty bar's menu, opened as add-widget.sh opens it: a right click
  # past the end of the left section.
  if key="$(bar_key)" && bar="$(ipc smoke instanceGeometry "$key" vgs.bar)" && section="$(ipc smoke barSectionGeometry "$key" left)" \
    && read -r x y < <(py_reply 'import json,sys
b=json.loads(sys.argv[1]); s=json.load(sys.stdin); x=s[0]+s[2]+12
print("%d %d" % (x,b[1]+b[3]/2) if b[0]<x<b[0]+b[2]/3 else "crowded")' "$bar" <<<"$section") \
    && [[ $x =~ ^[0-9]+$ ]] && hover "$x" "$y" && right_click "$x" "$y"; then
    expect_poll "the empty bar opens its menu" true ipc smoke readInstance "$key" vgs.bar spacerMenuOpen
    take_posed "add-widget-$1-menu"
    type_keys -k Escape || fail "Escape in the bar's menu failed"
    expect_poll "the bar's menu closes" false ipc smoke readInstance "$key" vgs.bar spacerMenuOpen
  else
    fail "the right click on the empty bar failed"
  fi
  cp -- "$saved" "$home/.config/vgshell/shell.json"
  expect "the saved configuration reloads after the chooser" ok ipc shell reloadConfig
}
# add_widget_shot_pane FIELD: FIELD of the chooser's one titled pane
# (Probe titledPaneContent), as JSON, or panes=<n> while another number
# shows.
add_widget_shot_pane() {
  ipc smoke titledPaneContent window vgs.bar | py_reply 'import json,sys
panes=json.load(sys.stdin)
print(json.dumps(panes[0][sys.argv[1]]) if len(panes)==1 else "panes=%d" % len(panes))' "$1"
}
# add_widget_shot_action ID: plugin ID's row action in the chooser (Probe
# chooserRows), "absent" while no row shows it.
add_widget_shot_action() {
  ipc smoke chooserRows | py_reply 'import json,sys
rows=[r for r in json.load(sys.stdin) if r["id"]==sys.argv[1]]
print(json.dumps(rows[0]["action"]) if len(rows)==1 else "absent")' "$1"
}

# The Bar page's Workspaces placement field type, in a tree from before
# vgs.workspaces.
workspaces_shot_bar_field() { ipc smoke invokeInstance window vgs.settings fieldBoolean '{"id":"vgs.bar/left-workspaces","key":""}' | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("type")))'; }

scene_workspaces() { # MODE
  local saved="$sandbox/workspaces-scene-$1.json" config="$home/.config/vgshell/shell.json" lua="$home/.config/hypr/hyprland.lua"
  local second=SMOKE-WS-SHOT saved_output="$SHOT_OUTPUT" id=vgs.bar/left-workspaces split=false n pid pids=() made=false
  if ships_plugin vgs.workspaces; then id=vgs.workspaces; split=true; fi
  cp -- "$config" "$saved"
  hypr_lua_save "workspaces-scene-$1"
  # The rules load before the second monitor exists, since a reload would
  # drop the mode create_output gives it.
  if ws_rules "$lua" "$main_name" "$second"; then
    expect "the workspaces shot loads its workspace rules" ok hypr reload config-only
    expect_poll "the workspaces shot starts with 1 alone on the first monitor" "{\"1\":\"$main_name\"}" ws_placed
    if create_output "$second" >/dev/null; then
      made=true
      ok "the workspaces shot adds $second"
      expect_poll "$second gets a bar" 2 layer_count vgs:bar
      for n in 2 3 1; do
        expect "the workspaces shot focuses workspace $n" ok hypr dispatch "hl.dsp.focus({ workspace = \"$n\" })"
        expect_poll "workspace $n is focused for its window" "$n" ws_focused
        if open_toplevel "$sandbox/workspaces-shot-$1-$n.log" smoke.workspaces "Workspace $n"; then pids+=("$toplevel_pid"); else fail "the workspace $n window maps"; fi
      done
      expect_poll "the first monitor holds 1 and $second holds 2 and 3" "{\"1\":\"$main_name\",\"2\":\"$second\",\"3\":\"$second\"}" ws_placed
      if [[ $split == true ]]; then
        ws_set '{"thisDisplayOnly": true}' || fail "Split by display could not be turned on"
        expect_poll "the first bar shows the 1 it holds" '[[1,true]]' ws_pills "$main_name" "$id"
        expect_poll "$second's bar shows the 2 and 3 it holds and lights the 3 it shows" '[[2,false],[3,true]]' ws_pills "$second" "$id"
      else
        expect_poll "the first bar shows 1, 2 and 3" '[[1,true],[2,false],[3,false]]' ws_pills "$main_name" "$id"
        expect_poll "$second's bar shows 1, 2 and 3" '[[1,true],[2,false],[3,false]]' ws_pills "$second" "$id"
      fi
      take "workspaces-$1-bar-first"
      SHOT_OUTPUT="$second"
      take "workspaces-$1-bar-second"
      SHOT_OUTPUT="$saved_output"
      if [[ $split == true ]]; then
        settings_page_open vgs.workspaces
        take "workspaces-$1-settings"
        settings_page_close vgs.workspaces
      else
        settings_page_open vgs.bar
        expect_poll "the Bar's page draws its Workspaces field" '"boolean"' workspaces_shot_bar_field
        take "workspaces-$1-bar-settings"
        settings_page_close vgs.bar
      fi
    else
      fail "the workspaces shot could not add $second"
    fi
  else
    fail "the workspaces shot could not write its workspace rules"
  fi
  for pid in "${pids[@]}"; do close_toplevel "$pid" "the workspaces shot closes its window"; done
  if [[ $made == true ]]; then
    expect "the workspaces shot removes $second" ok hypr output remove "$second"
    expect_poll "one bar is left after $second goes" 1 layer_count vgs:bar
  fi
  hypr_lua_restore "workspaces-scene-$1"
  expect "the harness's configuration reloads after the workspaces shot" ok hypr reload config-only
  expect_poll "the harness's workspaces return after the workspaces shot" "{\"1\":\"$main_name\",\"100\":\"$main_name\",\"2\":\"$main_name\"}" ws_placed
  cp -- "$saved" "$config.next" && mv -T -- "$config.next" "$config" || fail "the user file is put back after the workspaces shot"
  expect "the saved configuration reloads after the workspaces shot" ok ipc shell reloadConfig
}

# The production traffic views over a fixture service in the sandbox copy.
traffic_shot_setting() {
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY2' || return 1
import json, os, sys
path, show = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.traffic"), None)
if row is None:
    row = {"id": "vgs.traffic"}
    rows.append(row)
row["show"] = show
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY2
  expect "Traffic's display mode reloads" ok ipc shell reloadConfig
  expect_poll "Traffic shows $1" "\"$1\"" ipc smoke readInstance "$(bar_key)" vgs.traffic showMode
}
scene_traffic() { # MODE
  local state show box
  expect "Traffic hides for its Before image" ok ipc shell setPluginPlaced vgs.traffic false
  take "traffic-$1-before-bar"
  expect "Traffic is placed for its After images" ok ipc shell setPluginPlaced vgs.traffic true
  for show in both download upload; do
    traffic_shot_setting "$show" || fail "Traffic's $show setting failed"
    take "traffic-$1-bar-$show"
    box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.traffic)" || box=absent
    record_item "traffic-$1-bar-$show" "$box"
  done
  traffic_shot_setting both || fail "Traffic's both setting failed"
  for state in apps measuring idle capture-needed no-bandwhich; do
    if [[ $state == no-bandwhich ]]; then
      rm -- "${shim:?}/bandwhich"
      tree_rescan "Traffic's missing optional tool is scanned"
    fi
    expect "Traffic's $state fixture publishes" ok ipc vgs.traffic invoke scene "$state"
    click_centre "$(bar_key)" vgs.traffic || fail "opening Traffic's $state panel failed"
    expect_poll "Traffic's panel opens" true ipc smoke readInstance panel vgs.traffic visible
    expect "Traffic's panel takes focus for its image" focused ipc smoke invokeInstance panel vgs.traffic focusInstance ""
    take "traffic-$1-panel-$state"
    box="$(ipc smoke instanceGeometry panel vgs.traffic)" || box=absent
    record_item "traffic-$1-panel-$state" "$box"
    expect "Traffic's panel hides" ok ipc shell hide panel vgs.traffic
    # The hide answers before the popup is gone; a click on the widget
    # then does not open it, so the next state's click waits.
    expect_poll "Traffic's panel is gone" absent ipc smoke readInstance panel vgs.traffic visible
  done
  cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$shim/bandwhich"
  tree_rescan "Traffic's optional tool stand-in is scanned for Settings"
  expect "Traffic's capture-needed fixture publishes for Settings" ok ipc vgs.traffic invoke scene capture-needed
  expect "Settings opens Traffic's page" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.traffic"}'
  expect "Settings selects Traffic" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.traffic
  expect_poll "Settings shows Traffic" '"vgs.traffic"' settings_page
  take "traffic-$1-settings-display"
  page_details
  ipc smoke revealText "$settings_kind" vgs.settings Button "Allow" >/dev/null || fail "Traffic's capture action was not revealed"
  take "traffic-$1-settings-capture"
  rm -- "${shim:?}/bandwhich"
  tree_rescan "Traffic's missing optional tool is scanned for Settings"
  expect "Traffic's absent capture fixture publishes for Settings" ok ipc vgs.traffic invoke scene no-bandwhich
  ipc smoke revealText "$settings_kind" vgs.settings RowAction "Install optional tools" >/dev/null || fail "Traffic's optional requirement was not revealed"
  take "traffic-$1-settings-requirements"
  settings_close
  cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$shim/bandwhich"
  tree_rescan "Traffic restores its optional tool stand-in"
  expect "Traffic restores its apps fixture" ok ipc vgs.traffic invoke scene apps
}

# The Key Hints window, with the pointer parked.
scene_keyhints() { # MODE
  expect "the Key Hints window summons" ok ipc shell summon window vgs.keyhints '{}'
  expect_poll "the Key Hints window maps" 1 window_count "Key Hints"
  expect "the Key Hints window's root takes the focus" focused ipc smoke invokeInstance window vgs.keyhints focusInstance ""
  park_pointer
  take "keyhints-$1"
  expect "the Key Hints window hides" ok ipc shell hide window vgs.keyhints
  expect_poll "the Key Hints window is gone" 0 window_count "Key Hints"
}

# jarvis_scripted_restore BEFORE_BACKEND BEFORE_ENGINE: the sandbox
# copies of the daemon and the engine scripted.js instruments, put back
# from their saved copies, without the fixture it placed beside them or
# the voice mute a console tour leaves.
jarvis_scripted_restore() {
  local backend="$repo/shell/plugins/vgs.jarvis/backend"
  cp -- "$1" "$backend/jarvisd.js"
  cp -- "$2" "$backend/ChainedEngine.js"
  rm -f -- "${backend:?}/scripted-fixture.js" "$home/.local/state/vgshell/jarvis/voice-mute.json"
}

# Jarvis Console over the scripted daemon fixture. It mutates only the
# sandbox copy of the daemon and engine, then restores them before leaving.
scene_jarvis-console() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" backend="$repo/shell/plugins/vgs.jarvis/backend/jarvisd.js"
  local engine="$repo/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
  local before_backend="$sandbox/jarvis-console-$1-jarvisd-before.js"
  local before_engine="$sandbox/jarvis-console-$1-engine-before.js"
  local before_config="$sandbox/jarvis-console-$1-config-before.json"
  local gates="$sandbox/jarvis-console-$1-gates" startup_gate="$sandbox/jarvis-console-$1-startup-gate"
  local startup_seen="$sandbox/jarvis-console-$1-startup-seen"
  cp -- "$backend" "$before_backend"
  cp -- "$engine" "$before_engine"
  cp -- "$home/.config/vgshell/shell.json" "$before_config"
  mkdir -p -- "$gates"
  jarvis_console_last() {
    ipc smoke jarvisProcess | py_reply '
import json,sys
s=json.load(sys.stdin)["status"].get("conversation", [])
print("none" if not s else s[-1]["role"]+":"+s[-1]["text"]+":"+s[-1]["stage"])
'
  }
  jarvis_console_lifetime() { ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["lifetime"]["kind"])'; }
  jarvis_console_approval() {
    ipc smoke jarvisProcess | py_reply '
import json,sys
a=json.load(sys.stdin)["status"]["detail"]["state"]["approval"]
print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else a["kind"])
'
  }
  jarvis_console_voice_mute() { ipc smoke jarvisProcess | py_reply 'import json,sys; print(json.load(sys.stdin)["status"]["detail"]["state"]["voiceMute"]["kind"])'; }
  jarvis_console_focused() {
    ipc smoke itemValues window vgs.jarvis TextArea activeFocus | py_reply '
import json,sys
print("true" if any(row.get("activeFocus") is True for row in json.load(sys.stdin)) else "false")
'
  }
  jarvis_console_field_text() { ipc smoke readShownDescendant window vgs.jarvis TextArea text; }
  jarvis_console_summon() {
    expect "the Jarvis console summons" ok ipc shell summon window vgs.jarvis '{}'
    expect_poll "the Jarvis console maps" 1 window_count Jarvis
    expect_poll "the Jarvis console text field has focus" true jarvis_console_focused
  }
  jarvis_setup_requirements
  "$node_bin" "$checkout/scripts/fixtures/jarvis/prepare.js" --gate-daemon "$backend" "$startup_gate" "$startup_seen"
  tree_rescan "the Jarvis gated daemon is scanned"
  expect "enabling vgs.jarvis for the not-ready console image is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis gated daemon starts" starting jarvis_console_lifetime
  jarvis_console_summon
  park_pointer
  take_posed "jarvis-console-$1-not-ready"
  expect "the Jarvis console hides after the not-ready image" ok ipc shell hide window vgs.jarvis
  expect "disabling vgs.jarvis after the not-ready image is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after the not-ready image" absent ipc smoke jarvisProcess
  jarvis_scripted_restore "$before_backend" "$before_engine"

  jarvis_asks_fixture "$checkout"
  expect "the package fixture Home is selected for console images" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --held-approvals "$backend"
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --console-data "$backend"
  tree_rescan "the Jarvis scripted daemon is scanned"
  expect "enabling vgs.jarvis for console images is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis scripted daemon answers hello" ready jarvis_started
  jarvis_console_summon
  park_pointer
  take_posed "jarvis-console-$1-empty"
  type_keys "Draft message for Jarvis" || fail "typing a Jarvis console draft failed"
  expect_poll "the Jarvis console draft is shown" '"Draft message for Jarvis"' jarvis_console_field_text
  park_pointer
  take_posed "jarvis-console-$1-draft"
  type_keys -M ctrl a -m ctrl -k BackSpace || fail "clearing the Jarvis console draft failed"
  expect_poll "the Jarvis console draft clears" '""' jarvis_console_field_text
  expect "the Jarvis console IPC says a typed turn" ok ipc vgs.jarvis invoke say "typed from console"
  expect_poll "the Jarvis console shows the typed user line" "user:typed from console:final" jarvis_console_last
  park_pointer
  take_posed "jarvis-console-$1-thinking"
  : >"$gates/approve-action"
  expect_poll "the Jarvis console turn holds a drawn confirmation" drawn jarvis_console_approval
  park_pointer
  take_posed "jarvis-console-$1-confirming"
  expect "the Jarvis console confirmation stops" ok ipc vgs.jarvis invoke stop ''
  expect_poll "the stopped confirmation ends" none jarvis_console_approval
  # A refused say sends nothing, so the poll sends the turn once.
  expect_poll "the Jarvis console IPC says the typed turn again" ok ipc vgs.jarvis invoke say "typed from console"
  expect_poll "the Jarvis console shows the repeated typed line" "user:typed from console:final" jarvis_console_last
  : >"$gates/brain"
  expect_poll "the Jarvis console shows the scripted reply" "assistant:scripted utterance:partial" jarvis_console_last
  park_pointer
  take_posed "jarvis-console-$1-reply"
  jarvis_console_approved_sheets "$1"
  expect "the Jarvis console mutes Jarvis's voice" ok ipc vgs.jarvis invoke voice-mute ''
  expect_poll "muted Jarvis reaches the console" on jarvis_console_voice_mute
  # The README images are cut from this shot, so it waits for rest chrome:
  # the tour above leaves the scroll bar fading.
  take "jarvis-console-$1-muted"
  record_item "jarvis-console-$1-muted" "$(surface_box window:Jarvis)"
  expect "the Jarvis console hides after its images" ok ipc shell hide window vgs.jarvis
  expect "disabling vgs.jarvis after its console images is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after its console images" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  user_config_restore "$before_config"
  expect "the console capture restores the selected Home" ok ipc shell reloadConfig
  jarvis_restore_requirements
  jarvis_scripted_restore "$before_backend" "$before_engine"
  tree_rescan "the stock Jarvis files are scanned after console images"
  jarvis_notice_close
}

# The jarvis-speech-only scene: Chat over the scripted daemon fixture under
# a voice that takes speech only, with the pointer on the locked message
# box, its reason shown, then at rest. Jarvis's AI model is an Anthropic
# key with a saved model and effort, whose fixed model list
# (AccountProviders.js) the console reads with no key and no network, so
# the model and effort row stands under the notice as a signed-in user's
# does. The row follows the sign-in, whatever the voice.
scene_jarvis-speech-only() { # MODE
  local backend="$repo/shell/plugins/vgs.jarvis/backend/jarvisd.js"
  local engine="$repo/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
  local before_backend="$sandbox/jarvis-speech-only-$1-jarvisd-before.js"
  local before_engine="$sandbox/jarvis-speech-only-$1-engine-before.js"
  local before_config="$sandbox/jarvis-speech-only-$1-config-before.json"
  local state="$home/.local/state/vgshell/jarvis" before_keys="$sandbox/jarvis-speech-only-$1-keys-before.json"
  local gates="$sandbox/jarvis-speech-only-$1-gates" rect x y brain
  cp -- "$backend" "$before_backend"
  cp -- "$engine" "$before_engine"
  cp -- "$home/.config/vgshell/shell.json" "$before_config"
  rm -f -- "${before_keys:?}"
  mkdir -p -- "$gates" "$state" "$sandbox/jarvis-speech-only-no-path"
  [[ ! -e $state/keys.json ]] || cp -- "$state/keys.json" "$before_keys"
  # A saved key reference holds metadata only (Secrets.js reference); the
  # sandbox keyring holds no key under it.
  python3 - "$state/keys.json" <<'PY' || fail "the Anthropic key reference is not written"
import json,os,sys
held=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else []
origin="https://api.anthropic.com"
held.append({"provider":"anthropic","account":"Sandbox","origin":origin,
             "attributes":{"service":"vgs-jarvis","provider":"anthropic","account":"Sandbox","origin":origin}})
open(sys.argv[1],"w").write(json.dumps(held)+"\n")
PY
  brain="$(env -i PATH="$sandbox/jarvis-speech-only-no-path" HOME="$home" XDG_STATE_HOME="$home/.local/state" XDG_CONFIG_HOME="$home/.config" \
    XDG_DATA_HOME="$home/.local/share" "$node_bin" "$repo/shell/plugins/vgs.jarvis/backend/accounts.js" --tree "$repo" list |
    py_reply 'import json,sys; print(next(a["id"] for a in json.load(sys.stdin) if a["provider"]=="anthropic" and a["source"]["kind"]=="keyring"))')" ||
    fail "the account helper lists no id for the Anthropic key"
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # The key with a saved model and effort, as a user who chose them has:
  # the console shows that choice alone until its list read answers, and
  # the list's choices after (AccountProviders.modelChoice).
  python3 - "$home/.config/vgshell/shell.json" "$brain" <<'PY' || fail "the Jarvis AI model settings are not written"
import json,sys
value=json.load(open(sys.argv[1]))
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
row.update({"brain": sys.argv[2], "model": "claude-opus-5-5", "effort": "high"})
open(sys.argv[1],"w").write(json.dumps(value))
PY
  expect "the Jarvis AI model settings are delivered" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend" "$gates" --duplex
  tree_rescan "the Jarvis speech-only daemon is scanned"
  expect "enabling vgs.jarvis for the speech-only images is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis speech-only daemon answers hello" ready jarvis_started
  expect "the Jarvis console summons" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps" 1 window_count Jarvis
  expect_poll "Chat shows a voice that takes speech only" true ipc smoke readInstance window vgs.jarvis speechOnly
  # The package answers as the main, so Chat shows no forwarding warning,
  # and the console has read the key's models and their efforts.
  jarvis_speech_only_values() {
    ipc smoke readInstance window vgs.jarvis values | py_reply 'import json,sys
v=json.load(sys.stdin)
print(json.dumps([(v.get("mainReach") or {}).get("kind"), len(v.get("models") or []) > 0, len(v.get("efforts") or []) > 0]))'
  }
  expect_poll "Chat reads the main Jarvis and offers the key's models and efforts" '["main", true, true]' jarvis_speech_only_values
  # The locked area reads no hover of its own, so the pointer goes to its
  # centre and the reason's own reading settles it.
  rect="$(ipc smoke windowGeometry window vgs.jarvis TextArea "")" || rect=unreadable
  if [[ $rect == \[* ]] && read -r x y < <(at_centre window:Jarvis "$rect"); then
    hover "$x" "$y" || fail "the pointer did not reach the message box"
    expect_poll "the locked message box shows its reason" true ipc smoke readMatchingDescendant window vgs.jarvis Tooltip text "Typing is off for this voice." opened
    take_posed "jarvis-speech-only-$1-reason"
  else
    fail "the message box has no box: $rect"
  fi
  take "jarvis-speech-only-$1-rest"
  expect "the Jarvis console hides after its speech-only images" ok ipc shell hide window vgs.jarvis
  expect "disabling vgs.jarvis after its speech-only images is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after its speech-only images" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  user_config_restore "$before_config"
  expect "the speech-only capture restores the selected Home and AI model" ok ipc shell reloadConfig
  if [[ -e $before_keys ]]; then cp -- "$before_keys" "$state/keys.json"; else rm -f -- "${state:?}/keys.json"; fi
  jarvis_restore_requirements
  jarvis_scripted_restore "$before_backend" "$before_engine"
  tree_rescan "the stock Jarvis files are scanned after the speech-only images"
  jarvis_notice_close
}

# These are production views: only the package command and scripted brain
# are fixtures. State poses are driven through the same canonical IPC that
# a user action uses; the smoke row separately owns dialog/keyboard paths.
jarvis_console_approved_sheets() { # MODE
  jarvis_console_ask_kind() { ipc smoke readInstance window vgs.jarvis activeAsks | py_reply 'import json,sys; v=next(r for r in json.load(sys.stdin) if r["what"]==sys.argv[1]); print(v["kind"]+":"+v["state"])' "$1"; }
  jarvis_asks_ready
  jarvis_asks_tab Chat || fail "opening Chat for its image failed"
  park_pointer
  take_posed "jarvis-console-$1-now"
  jarvis_asks_tab "Needs you" || fail "opening Needs you for its image failed"
  expect_poll "the primary Needs you image has three canonical asks" '[3, 0]' jarvis_asks_read counts
  expect_poll "the bar badge shows the same three asks" 3 jarvis_asks_badge
  park_pointer
  take_posed "jarvis-console-$1-needs-you"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Approve the update on px13" Button Later >/dev/null || fail "revealing the fleet row actions failed"
  park_pointer
  take_posed "jarvis-console-$1-needs-you-bottom"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Review the console design" Button Later >/dev/null || fail "revealing the tracker-item ask failed"
  expect_poll "the tracker-item ask stands open at rest" tracker-item:open jarvis_console_ask_kind "Review the console design"
  take "jarvis-console-$1-needs-you-tracker"
  ipc smoke scrollTo window vgs.jarvis 0 >/dev/null || fail "returning Needs you to its top failed"
  jarvis_console_ask_dialog_sheets "$1"
  ipc smoke scrollTo window vgs.jarvis 0 >/dev/null || fail "returning Needs you to its top after dialog images failed"
  jarvis_console_recovery_sheet "$1"
  jarvis_asks_states
  expect_poll "the state image badge excludes its snoozed ask" 2 jarvis_asks_badge
  expect_poll "the state image tab count excludes its snoozed ask" 2 jarvis_asks_tab_badge
  click_item window:Jarvis window vgs.jarvis Checkbox "Show snoozed" || fail "opening the snoozed state for its image failed"
  expect_poll "the state image includes its snoozed asks" true ipc smoke readInstance window vgs.jarvis snoozedExpanded
  park_pointer
  take_posed "jarvis-console-$1-needs-you-states"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Approve the update on px13" Button Later >/dev/null || fail "revealing the snoozed date and actions failed"
  expect_poll "the scrolled snoozed image retains count two" 2 jarvis_asks_badge
  park_pointer
  take_posed "jarvis-console-$1-needs-you-states-bottom"
  jarvis_asks_tab History || fail "opening History for its image failed"
  park_pointer
  take_posed "jarvis-console-$1-history"
  local history_y
  history_y="$(ipc smoke sectionSpan window vgs.jarvis Problems | py_reply 'import json,sys; top,bottom,y,height=json.load(sys.stdin); print(round(max(0,top-height/2)))')" || fail "reading the History tasks/problem boundary failed"
  ipc smoke scrollTo window vgs.jarvis "$history_y" >/dev/null || fail "revealing History tasks and the first problem failed"
  park_pointer
  take_posed "jarvis-console-$1-history-bottom"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "Check keyboard navigation" Button Stop >/dev/null || fail "revealing a History task row's actions failed"
  expect_poll "a running task's row shows its own Open and Stop" '["open", "stop"]' jarvis_console_task_actions "Check keyboard navigation"
  take "jarvis-console-$1-history-tasks"
  # The first problem row, whichever record is newest: its sentence, its
  # cause and the action its link takes.
  local problem_title="" problem_action=""
  { IFS= read -r problem_title && IFS= read -r problem_action; } < <(ipc smoke readInstance window vgs.jarvis historyProblems | py_reply '
import json,sys
row=json.load(sys.stdin)[0]
assert row["title"] and row["body"] and row["action"]
print(row["title"]); print(row["action"])
') || fail "the first History problem holds no sentence, cause and action"
  ipc smoke revealScopedText window vgs.jarvis MessageRow "$problem_title" LinkText "$problem_action" >/dev/null || fail "revealing the first History problem failed"
  take "jarvis-console-$1-history-problems"
  ipc smoke scrollTo window vgs.jarvis 0 >/dev/null || fail "returning History to its search and grouping failed"
  click_in window:Jarvis window vgs.jarvis ResultsFilter "All types" || fail "opening the result filter for its image failed"
  expect_poll "History opens its result-type choices" true ipc smoke readShownDescendant window vgs.jarvis ResultsFilter listOpen
  park_pointer
  take_posed "jarvis-console-$1-history-filter-open"
  type_keys -k Escape || fail "closing the result filter after its image failed"
  expect_poll "History closes its result-type choices" false ipc smoke readShownDescendant window vgs.jarvis ResultsFilter listOpen
  jarvis_asks_tab Chat || fail "returning to Chat after console images failed"
}

jarvis_console_ask_dialog_sheets() { # MODE
  jarvis_asks_action "Choose the voice for tomorrow's briefing" Reply || fail "opening the Reply dialog for images failed"
  expect_poll "the Reply dialog gives its field keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
  expect "the empty Reply dialog explains its disabled Send" '"Write your reply first."' jarvis_asks_button_reason "Send reply"
  type_keys -k Tab || fail "reaching the disabled Send reply for its image failed"
  expect_poll "the disabled Send reply takes keyboard focus" true jarvis_asks_button_focus "Send reply"
  expect_poll "the disabled Reply reason is visible" true ipc smoke readMatchingDescendant window vgs.jarvis Tooltip text "Write your reply first." opened
  park_pointer
  take_posed "jarvis-console-$1-reply-empty"
  type_keys -M shift -k Tab -m shift || fail "returning to the Reply field failed"
  type_keys "Use the current voice for tomorrow's briefing." || fail "typing the Reply draft for its image failed"
  expect_poll "the Reply draft enables Send reply" '""' jarvis_asks_button_reason "Send reply"
  park_pointer
  take_posed "jarvis-console-$1-reply-draft"
  type_keys -k Tab -k Tab -k Return || fail "cancelling the Reply draft by keyboard failed"
  expect_poll "Cancel closes Reply without submitting it" closed jarvis_asks_editing
  expect "the cancelled Reply sends no package action" 0 jarvis_asks_calls reply count

  jarvis_asks_action "Approve the update on px13" Later || fail "opening the Later dialog for images failed"
  expect_poll "the Later dialog opens its date editor" '"later"' jarvis_asks_editor
  expect_poll "the Later date field has keyboard focus" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Down || fail "opening the Later calendar for its image failed"
  expect_poll "the Later calendar is open" true jarvis_asks_picker_open
  park_pointer
  take_posed "jarvis-console-$1-later-calendar"
  type_keys -k Right -k Return || fail "choosing a future day for the Later image failed"
  expect_poll "the date choice closes the calendar" false jarvis_asks_picker_open
  expect_poll "the date choice returns focus to its field" true ipc smoke activeFocusWithin window vgs.jarvis DateField
  type_keys -k Tab -k Down || fail "choosing Noon for the Later image failed"
  expect_poll "the Later return time reads Noon" '"Noon"' ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
  park_pointer
  take_posed "jarvis-console-$1-later-selected"
  type_keys -k Tab -k Tab -k Return || fail "cancelling the Later choice by keyboard failed"
  expect_poll "Cancel closes Later without snoozing" closed jarvis_asks_editing
  expect "the cancelled Later sends no package action" 0 jarvis_asks_calls later count
  expect_poll "dialog images retain the three canonical active asks" '[3, 0]' jarvis_asks_read counts
}

# A Done whose receipt is lost: the package records it and answers nothing
# readable, so Needs you holds the request unconfirmed and names it in its
# recovery notice. Its Retry sends the same request once the
# package answers again, which confirms it from the recorded receipt.
jarvis_console_recovery_sheet() { # MODE
  jarvis_console_unconfirmed() { ipc smoke readInstance window vgs.jarvis unconfirmedRequest | py_reply 'import json,sys; v=json.load(sys.stdin); print("none" if v is None else v["action"]+":"+v["id"])'; }
  jarvis_console_recovery_shown() { ipc smoke readInstance window vgs.jarvis askRecoveryText | py_reply 'import json,sys; print(str(json.load(sys.stdin)!="").lower())'; }
  jarvis_asks_control --mode receipt-malformed || fail "losing the package receipt for the recovery image failed"
  expect "the recovery image sends Done through the package boundary" ok jarvis_asks_request done tracker-design "The design has been checked."
  expect_poll "the lost receipt leaves Done unconfirmed" unknown jarvis_asks_answer
  expect_poll "Needs you holds the unconfirmed Done" done:tracker-design jarvis_console_unconfirmed
  expect_poll "Needs you shows its recovery line" true jarvis_console_recovery_shown
  take "jarvis-console-$1-needs-you-recovery"
  jarvis_asks_control --mode ready || fail "restoring the package receipt after the recovery image failed"
  click_item window:Jarvis window vgs.jarvis RowAction "Retry" || fail "retrying the unconfirmed Done failed"
  expect_poll "the retried Done is confirmed" accepted jarvis_asks_answer
  expect_poll "the confirmed Done leaves nothing to recover" none jarvis_console_unconfirmed
  expect_poll "the confirmed Done reads as checking" checking jarvis_asks_read row tracker-design
}

scene_jarvis-history() { # MODE
  local backend="$repo/shell/plugins/vgs.jarvis/backend/jarvisd.js"
  local engine="$repo/shell/plugins/vgs.jarvis/backend/ChainedEngine.js"
  local saved="$sandbox/jarvis-history-$1" control size rejected
  cp -- "$backend" "$saved-backend"
  cp -- "$engine" "$saved-engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved-config"
  jarvis_asks_fixture "$checkout"
  expect "the History capture selects its private package Home" ok ipc shell reloadConfig
  jarvis_history_tabs() { ipc smoke itemValues window vgs.jarvis Tabs currentIndex | py_reply 'import json,sys; print(json.dumps([r.get("currentIndex") for r in json.load(sys.stdin)]))'; }
  jarvis_history_entries() {
    ipc smoke itemValues window vgs.jarvis Label text,visible | py_reply '
import json,sys
rows=json.load(sys.stdin)
problems=[r.get("text") for r in rows if r.get("visible") and r.get("text") in ["Deleting a file was refused.", "Sending content was withheld.", "Voice stopped."]]
print(json.dumps(sorted(problems)))
'
  }
  jarvis_history_check() {
    local before="$failures"
    expect_poll "History is the current tab" '[2]' jarvis_history_tabs
    expect_poll "History draws all three planted entries" '["Deleting a file was refused.", "Sending content was withheld.", "Voice stopped."]' jarvis_history_entries
    [[ $failures == "$before" ]]
  }
  jarvis_setup_requirements
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$backend" "$saved-gates" --mapped-indicator
  # The console fixture's three records draw a list with more than one separator.
  for control in empty planted; do
    if [[ $control == planted ]]; then
      "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --console-data "$backend"
    fi
    tree_rescan "the History $control fixture is scanned"
    expect "Jarvis enables for History $control" ok ipc shell setPluginEnabled vgs.jarvis true
    expect_poll "the History daemon answers hello" ready jarvis_started
    close_notices
    for size in default narrow; do
      [[ $size != narrow ]] || narrow_begin
      expect "the History console summons" ok ipc shell summon window vgs.jarvis '{}'
      expect_poll "the History console maps" 1 window_count Jarvis
      expect_poll "the History console composer has focus" true ipc smoke activeFocusWithin window vgs.jarvis TextArea
      type_keys -M ctrl -k Tab -k Tab -m ctrl || fail "selecting History failed"
      expect_poll "History is the current tab" '[2]' jarvis_history_tabs
      jarvis_history_filter Problems || fail "selecting only History problems failed"
      if [[ $control == empty ]]; then
        rejected="$(
          failures=0 behaviour_failures=0
          jarvis_history_check >"$saved-control.log" || true
          echo "$failures"
        )"
        expect "control: no planted log fails the History scene" 1 echo "$rejected"
        sed 's/^/  CONTROL  /' "$saved-control.log"
      else
        if jarvis_history_check; then
          park_pointer
          take_posed "jarvis-history-$1-$size"
        fi
      fi
      expect "the History console hides" ok ipc shell hide window vgs.jarvis
      [[ $size != narrow ]] || narrow_end
      [[ $control != empty ]] || break
    done
    expect "Jarvis disables after History $control" ok ipc shell setPluginEnabled vgs.jarvis false
    expect_poll "the History daemon is gone" absent ipc smoke jarvisProcess
  done
  cp -- "$saved-backend" "$backend"
  cp -- "$saved-engine" "$engine"
  rm -f -- "$repo/shell/plugins/vgs.jarvis/backend/scripted-fixture.js"
  jarvis_asks_restore
  user_config_restore "$saved-config"
  expect "the History capture restores its selected Home" ok ipc shell reloadConfig
  jarvis_restore_requirements
  tree_rescan "the stock Jarvis files are scanned after History images"
  jarvis_notice_close
}

# The clipboard history over the copies its setup made, the newest copy
# selected under the pinned one, with the pointer parked.
scene_clipboard() { # MODE
  expect "the clipboard history summons" ok ipc vgs.clipboard invoke toggle ''
  expect_poll "the clipboard history maps its overlay" 1 layer_count vgs:overlay
  expect_poll "the clipboard history holds the keyboard" true ipc smoke activeFocusIn overlay vgs.clipboard
  type_keys -k Down || fail "sending Down failed"
  expect_poll "Down selects the newest copy" 1 ipc smoke readInstance overlay vgs.clipboard current
  expect "the clipboard history root takes the focus" focused ipc smoke invokeInstance overlay vgs.clipboard focusInstance ""
  park_pointer
  take "clipboard-$1"
  type_keys -k Escape || fail "sending Escape failed"
  expect_poll "the clipboard history closes" 0 layer_count vgs:overlay
}

# voice_dictates: whether the tree's Voice dictates through the core's
# `dictation` capability, over the daemon the core starts; a tree from
# before it follows voxtype's status stream itself.
voice_dictates() { grep -qF '"dictation"' "$tree/shell/plugins/vgs.voice/manifest.json"; }
# voice_stand_ins: the smoke's voxtype stand-in and its wtype
# (scripts/smoke/fixtures/voxtype/) in the shell's stand-in directory, so
# the daemon the core starts for Voice hears no microphone and types
# nothing. Its copy answers the config and info verbs from this run's
# files, as rows/voice.sh's does: dictation sounds read on, and the model
# reads installed once voice_model_installed exists.
voice_model_installed="$sandbox/voice-model-installed"
voice_stand_ins() {
  printf 'true\n' >"$sandbox/voice-feedback-value"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'voice_installed=%q voice_feedback=%q voice_feedback_sets=%q\n' "$voice_model_installed" "$sandbox/voice-feedback-value" "$sandbox/voice-feedback-sets"
    printf 'voice_feedback_unreadable=%q voice_feedback_refused=%q voice_feedback_dropped=%q\n' "$sandbox/voice-feedback-unreadable" "$sandbox/voice-feedback-refused" "$sandbox/voice-feedback-dropped"
    printf '. %q\n' "$repo/scripts/smoke/fixtures/voxtype/voxtype"
  } >"$shim/voxtype"
  cp -- "$repo/scripts/smoke/fixtures/voxtype/wtype" "$shim/wtype"
  chmod 755 "$shim/voxtype" "$shim/wtype"
}
voice_stand_ins_removed() { rm -f -- "${shim:?}/voxtype" "${shim:?}/wtype" "${voice_model_installed:?}"; }
# voxtype-audio-bridge's stand-in: a status line, then a frame every 50 ms
# until TERM. A tree whose Voice requires the bridge raises its requirement
# notice on an enable without it.
voice_bridge_stand_in() {
  cat >"$shim/voxtype-audio-bridge" <<'EOF'
#!/usr/bin/env bash
printf '{"status":"connected"}\n' || exit
trap 'exit 0' TERM
while :; do printf '{"peak":0.42,"rms":0.18,"vad":1,"ts_ms":0}\n' || exit; sleep 0.05; done
EOF
  chmod 755 "$shim/voxtype-audio-bridge"
}
# voice_enable_notice_closed LABEL: on a tree whose Voice requires voxtype,
# an enable that leaves voxtype or its bridge missing raises Voice's
# requirement notice, read and closed with Not now; a tree from before
# raises none, and closes nothing.
voice_enable_notice_closed() {
  tree_has shell/plugins/vgs.voice/manifest.json '"install": "on-request"' || return 0
  expect_poll "$1 raises Voice's requirement notice" '"vgs.voice"' notice_plugin
  close_notices
}
# The capability's state as Voice reads it: its daemon and what Voice
# shows of its own dictation.
voice_daemon() { ipc smoke readInstance service vgs.voice dictationState | py_reply 'import json,sys; d=json.load(sys.stdin); print(d["daemon"], d["phase"])'; }
# A failed Voice state must not produce an image labelled as that state.
# The scene keeps running so its stand-ins and enablement are restored.
voice_take() { # NAME
  if [[ $failures == "$voice_scene_failures" ]]; then take "$1"; fi
}

# Voice's on-screen display over the bare desktop: Voice records through
# the core over the voxtype stand-in, or on a tree from before that a
# stand-in status stream holds recording, and the stand-in bridge prints a
# frame every 50 ms, then both are removed with the plugin disabled.
scene_voice() { # MODE
  local voice_scene_failures="$failures" rejected
  rejected="$(
    failures=$((failures + 1))
    take() { printf 'captured\n'; }
    voice_take "voice-$1-osd"
  )"
  expect "control: a failed Voice state requests no capture" "" echo "$rejected"
  if voice_dictates; then
    voice_stand_ins
    : >"$voice_model_installed"
  else
    cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
[[ $* == 'status --follow --extended --format json' ]] || exit 0
printf '{"state":"recording","backend":"ONNX CPU","device":"default","model":"parakeet-tdt-0.6b-v3"}\n'
exec sleep infinity
EOF
  fi
  voice_bridge_stand_in
  chmod 755 "$shim/voxtype"
  rescan "the Voice stand-ins are scanned"
  expect "enabling vgs.voice for its display is allowed" ok ipc shell setPluginEnabled vgs.voice true
  if voice_dictates; then
    expect_poll "the core's daemon is ready for Voice's display" "ready idle" voice_daemon
    expect "Voice starts a recording for its display" ok ipc vgs.voice invoke toggle ""
  fi
  expect_poll "Voice draws its plasma orb while recording" 1 ipc smoke layerItemsWith vgs.voice Plasma active true
  expect_poll "the stand-in's frames reach Voice" true voice_level_flowing
  park_pointer
  voice_take "voice-$1-osd"
  expect "disabling vgs.voice after its display is allowed" ok ipc shell setPluginEnabled vgs.voice false
  expect_poll "Voice's display is gone" 0 ipc smoke layerItemsWith vgs.voice Plasma active true
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge"
  rescan "the Voice stand-ins are removed"
}
# Publish JSON under KEY through the held status provider, its reply.
# qs ipc call strips the brackets of an argument that opens with `[`
# (Probe.qml's invokeInstanceArgs), so a list goes with a leading space,
# which JSON.parse skips.
held_status_set() { # KEY JSON
  local value="$2"
  [[ $value == \[* ]] && value=" $value"
  ipc smoke heldStatusSet "$1" "$value"
}
# Whether the Settings tab draws the Voice group's API key field.
jarvis_api_key_drawn() { ipc smoke invokeInstance "$settings_kind" vgs.settings fieldChoice '{"id":"vgs.jarvis","key":"voiceAccount"}' | py_reply 'import sys; print(sys.stdin.read().strip() not in ("absent", "no-select", ""))'; }
scene_jarvis-keys() { # MODE
  jarvis_setup_requirements
  tree_rescan "the Jarvis key capture requirements are scanned"
  expect "Jarvis enables for its key fields" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis key capture daemon answers" ready jarvis_started
  close_notices
  expect "Settings opens for Jarvis's keys" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for Jarvis's keys" 1 settings_count
  expect "Settings opens Jarvis's key page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "Jarvis's key page is shown" '"vgs.jarvis"' settings_page
  settings_tab_click Settings || return 1
  expect_poll "Jarvis's Settings tab is shown" Settings settings_tab_text
  jarvis_anchor_shot "jarvis-keys-$1" SectionHeader Keys
  # A tree with the Providers and keys list draws the Voice fields Provider
  # and API key over a cloud voice and a stand-in key: the saved Realtime
  # arrives through a reload, which starts no key form, and the key offer
  # through the held status.
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"providerKeys"'; then
    local config="$home/.config/vgshell/shell.json" saved="$sandbox/jarvis-keys-config-before"
    cp -- "$config" "$saved" || fail "the settings before the Voice fields are not saved"
    python3 - "$config" <<'PYVOICE' || fail "the Voice fields' Realtime is not written"
import json, os, sys
config = sys.argv[1]
value = json.load(open(config))
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}; value["plugins"].append(row)
row["voiceProvider"] = "realtime"
open(config + ".next", "w").write(json.dumps(value))
os.replace(config + ".next", config)
PYVOICE
    expect "deliver Realtime for the Voice fields" ok ipc shell reloadConfig
    expect_poll "the API key field draws" True jarvis_api_key_drawn
    expect "the Jarvis status provider is held for the Voice fields" held ipc smoke holdStatus service vgs.jarvis
    expect "the stand-in voice key publishes" ok held_status_set voiceAccounts '[{"value":"keyring:stand-in-openai","label":"OpenAI"}]'
    jarvis_anchor_shot "jarvis-keys-$1-voice" SectionHeader Voice
    cp -- "$saved" "$config"
    expect "deliver the settings from before the Voice fields" ok ipc shell reloadConfig
  fi
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"mode": {"type": "enum"'; then
    jarvis_anchor_shot "jarvis-mode-$1" Field "Talk mode"
  fi
  settings_close
  expect "Jarvis disables after its key fields" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the Jarvis key capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_restore_requirements
}

# Production views, with the same private Session ports as jarvis-console.
# State transitions use Service.intent and the shipped say/stop IPC. Only
# the disposable microphone fact below replaces a UI input; no microphone,
# playback, provider, account or confirmation action runs.
scene_jarvis-states() { # MODE
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/jarvis-states-$1"
  local gates="$sandbox/jarvis-states-$1-gates" system_mute=false hide_show=false x y box
  tree_has shell/plugins/vgs.jarvis/WidgetView.js '"Hide Jarvis"' && hide_show=true
  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$plugin/Service.qml" "$saved/service"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"
  if [[ -f $home/.local/state/vgshell/jarvis/hidden.json ]]; then
    cp -p -- "$home/.local/state/vgshell/jarvis/hidden.json" "$saved/hidden"
  fi
  if tree_has shell/plugins/vgs.jarvis/Service.qml 'readonly property var microphoneMute:'; then
    system_mute=true
    python3 - "$plugin/Service.qml" <<'PYMIC'
from pathlib import Path
import sys
p = Path(sys.argv[1])
assert not p.is_symlink()
s = p.read_text()
old = '''readonly property var microphoneMute: !Pipewire.ready || microphoneSource === null || !microphoneSource.ready || microphoneSource.audio === null
        ? { kind: "unavailable" } : { kind: "ready", muted: microphoneSource.audio.muted }'''
new = '''property var microphoneMute: ({ kind: "ready", muted: false })
    function captureFixtureMicrophone(value) {
        microphoneMute = { kind: "ready", muted: value === "true" };
        return "ok";
    }'''
assert s.count(old) == 1
changed = s.replace(old, new)
assert changed != s
p.write_text(changed)
PYMIC
  fi
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # Hold keeps each capture open until the scene's Stop, on either saved
  # settings interface. The separate key scene retains the actual defaults.
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$plugin/manifest.json" <<'PYHOLD'
import json,sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
manifest = json.loads(Path(sys.argv[2]).read_text())
row = next(r for r in value["plugins"] if r["id"] == "vgs.jarvis")
if "holdToTalk" in manifest["settings"]: row["holdToTalk"] = True
else: row["mode"] = "hold"
print(json.dumps(value))
PYHOLD
  expect "the state capture selects its fixture Home and Hold setting" ok ipc shell reloadConfig
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$plugin/backend/jarvisd.js" "$gates" --mapped-indicator
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --held-approvals "$plugin/backend/jarvisd.js"
  tree_rescan "the Jarvis state capture fixtures are scanned"
  expect "Jarvis enables for state images" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for state images" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis state capture daemon answers" ready jarvis_started
  close_notices
  jarvis_asks_ready
  jarvis_capture_state() { # phase|gateReason|approvalDrawn|REGION
    ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="gateReason": print(d["state"]["gate"].get("reason", "none"))
elif sys.argv[1]=="approvalDrawn":
    a=d["state"]["approval"]
    print("drawn" if a["kind"]=="held" and a["shownAt"] is not None else "pending")
else: print(d["state"][sys.argv[1]]["kind"])' "$1"
  }
  jarvis_capture_look() {
    ipc smoke layerItems vgs.jarvis ParticleOrb active,phase | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["active"]]
print(rows[0]["phase"] if len(rows)==1 else "absent")'
  }
  jarvis_capture_microphone() { ipc smoke readInstance service vgs.jarvis microphoneMute | py_reply 'import json,sys; v=json.load(sys.stdin); print(str(v["kind"]=="ready" and v["muted"]).lower())'; }
  jarvis_capture_tip() { # NAME
    hover_widget "Jarvis's state tooltip is reached" vgs.jarvis || return 1
    expect_poll "Jarvis's state tooltip opens" true tooltip_opened vgs.jarvis
    take_posed "jarvis-states-$1"
    park_pointer
    expect_poll "Jarvis's state tooltip closes" false tooltip_opened vgs.jarvis
  }
  jarvis_capture_intent() { # INTENT
    expect "Jarvis receives $1 for its image" "" ipc smoke invokeInstance service vgs.jarvis intent "$1"
  }
  jarvis_capture_stop() {
    expect "Jarvis stops the posed turn" ok ipc vgs.jarvis invoke stop ''
    expect_poll "Jarvis's posed capture closes" closed jarvis_capture_state capture
    expect_poll "Jarvis's posed turn ends" none jarvis_capture_state turn
    expect_poll "Jarvis's posed playback ends" idle jarvis_capture_state playback
    expect_poll "Jarvis's posed request ends" none jarvis_capture_state approval
  }
  jarvis_capture_menu_read() { # bar|orb open|entries
    if [[ $1 == bar ]]; then
      local property=frameMenuEntries
      [[ $2 != open ]] || property=frameMenuOpen
      ipc smoke readInstance "$(bar_key)" vgs.jarvis "$property"
    else
      ipc smoke layerItems vgs.jarvis Bubble menuOpened,menuTexts | py_reply 'import json,sys
rows=[r[2] for r in json.load(sys.stdin) if r[2]["menuOpened"]]
print(json.dumps(bool(rows) if sys.argv[1]=="open" else rows[0]["menuTexts"] if len(rows)==1 else []))' "$2"
    fi
  }
  jarvis_capture_menu() { # bar|orb LABEL [IMAGE]
    local owner="$1" label="$2" image="${3:-}" point x y entries index step
    if [[ $owner == bar ]]; then
      bar_widget_reveal vgs.jarvis || return 1
      widget_right_click vgs.jarvis || return 1
    else
      point="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || return 1
      point="$(centre_of "$point")" || return 1
      [[ $point != none ]] || { fail "the Jarvis menu has no orb target"; return 1; }
      read -r x y <<<"$point"
      hover "$((x - 1))" "$y" && right_click "$x" "$y" || return 1
    fi
    expect_poll "the real $owner Jarvis menu opens" true jarvis_capture_menu_read "$owner" open
    entries="$(jarvis_capture_menu_read "$owner" entries)" || return 1
    index="$(py_reply 'import json,sys; rows=json.load(sys.stdin); print(rows.index(sys.argv[1]) if sys.argv[1] in rows else "absent")' "$label" <<<"$entries")" || return 1
    [[ $index =~ ^[0-9]+$ ]] || { fail "the $owner Jarvis menu has no $label"; return 1; }
    [[ -z $image ]] || take_posed "jarvis-states-$image"
    type_keys -k Home || return 1
    for ((step = 0; step < index; step++)); do type_keys -k Down || return 1; done
    type_keys -k Return || return 1
    expect_poll "the $label menu action closes" false jarvis_capture_menu_read "$owner" open
    park_pointer
  }
  jarvis_capture_hidden() {
    expect_poll "the real menu publishes the hidden choice" hidden jarvis_capture_state visibility
    expect_poll "the hidden overlay draws no orb" 0 ipc smoke layerItemsWith vgs.jarvis ParticleOrb visible true
    expect_poll "the hidden overlay draws no assistant words" 0 ipc smoke layerItemsWith vgs.jarvis Words visible true
    expect_poll "the widget draws its hidden J" '"vgs-letter-j-hidden"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem iconName
  }
  jarvis_capture_shown() {
    expect_poll "Show publishes the shown choice" shown jarvis_capture_state visibility
    expect_poll "Show restores the ordinary J" '"vgs-letter-j"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem iconName
  }
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready" '[0, 0]' jarvis_asks_read counts
  jarvis_capture_tip "$1-ready"
  jarvis_asks_control --seed 3
  expect "the three-ask fixture refreshes" ok jarvis_asks_refresh
  expect_poll "the three-ask publication is ready" '[3, 0]' jarvis_asks_read counts
  expect "the real console opens beside the count" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the real console maps beside the count" 1 window_count Jarvis
  jarvis_asks_tab "Needs you" || return 1
  expect_poll "the console tab reads the same three asks" 3 jarvis_asks_tab_badge
  take "jarvis-states-$1-asks"
  expect "the count comparison console hides" ok ipc shell hide window vgs.jarvis
  expect_poll "the count comparison console is gone" 0 window_count Jarvis
  jarvis_capture_intent talk-down
  expect_poll "the scripted capture opens after presentation" open jarvis_capture_state capture
  expect_poll "the listening orb draws" listening jarvis_capture_look
  jarvis_capture_tip "$1-listening"
  # The listening orb while its capture finds no pause in the input. A tree
  # that reports it draws the report's line; an older tree draws the orb
  # alone.
  if tree_has shell/plugins/vgs.jarvis/Session.js '"input-unbroken"'; then
    : >"$gates/input-unbroken"
    expect_poll "the scripted capture reports an input with no pause" unbroken jarvis_capture_state sound
    expect_poll "the overlay draws the report's line" 1 ipc smoke layerItemsWith vgs.jarvis LinkText visible true
  fi
  take "jarvis-states-$1-unbroken"
  if tree_has shell/plugins/vgs.jarvis/Session.js '"input-unbroken"'; then
    : >"$gates/input-sound"
    expect_poll "the scripted pause ends the report" none jarvis_capture_state sound
  fi
  box="$(control_box vgs:layer vgs.jarvis ParticleOrb active true)" || return 1
  box="$(centre_of "$box")" || return 1
  [[ $box != none ]] || { fail "the Jarvis orb has no hover point"; return 1; }
  read -r x y <<<"$box"
  hover "$x" "$y" || return 1
  expect_poll "the orb hover shows its icon row" 1 ipc smoke layerItemsWith vgs.jarvis RowButton label "Stop Jarvis"
  take_posed "jarvis-states-$1-hover"
  park_pointer
  if [[ $hide_show == true ]]; then
    expect_poll "the focused-output host has presented the current listening badge" '"listening"' ipc smoke readInstance service vgs.jarvis barIndicator
    jarvis_capture_menu orb "Hide Jarvis" "$1-hide-menu"
    jarvis_capture_hidden
    # The Service's barIndicator is derived from core-owned polish/sync/swap
    # records on the focused output. No scene writes an indicator message.
    expect_poll "hidden capture retains its real host-frame admission" '"listening"' ipc smoke readInstance service vgs.jarvis barIndicator
    expect_poll "hidden listening keeps the existing capture open" open jarvis_capture_state capture
    expect_poll "hidden listening retains the shared dot" '"success"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem stateDot
    expect_poll "hidden listening retains the shared asks count" '"3"' ipc smoke readDescendant "$(bar_key)" vgs.jarvis BarItem count
    jarvis_capture_tip "$1-hidden-listening"
    jarvis_capture_menu bar "Show Jarvis" "$1-show-menu"
    jarvis_capture_shown
    expect_poll "Show restores the listening orb" listening jarvis_capture_look
    take "jarvis-states-$1-shown"
  fi
  if [[ $system_mute == true ]]; then
    expect "the private microphone fact becomes muted" ok ipc smoke invokeInstance service vgs.jarvis captureFixtureMicrophone true
    expect_poll "the real service consumes the muted fact" true jarvis_capture_microphone
    expect_poll "the real overlay consumes the muted fact" 1 ipc smoke layerItemsWith vgs.jarvis Bubble micMuted true
    jarvis_capture_tip "$1-microphone-muted"
    expect "the private microphone fact becomes unmuted" ok ipc smoke invokeInstance service vgs.jarvis captureFixtureMicrophone false
  fi
  jarvis_capture_stop
  # Older trees unmap the idle conversation. Capture that actual absence,
  # not a replacement orb, beside the branch's persistent idle orb.
  expect_poll "the conversation reaches idle" idle jarvis_capture_state phase
  take "jarvis-states-$1-idle"
  if [[ $hide_show == true ]]; then
    jarvis_capture_menu bar "Hide Jarvis"
    jarvis_capture_hidden
    jarvis_capture_tip "$1-hidden-idle"
    jarvis_capture_menu bar "Show Jarvis"
    jarvis_capture_shown
  fi
  expect "the real typed-turn entry starts thinking" ok ipc vgs.jarvis invoke say "Show the capture example"
  expect_poll "the typed turn thinks" thinking jarvis_capture_state phase
  jarvis_capture_tip "$1-thinking"
  expect "Jarvis's voice mutes for the real caption view" ok ipc vgs.jarvis invoke voice-mute ''
  : >"$gates/brain"
  expect_poll "the scripted reply speaks" speaking jarvis_capture_state phase
  expect_poll "the speaking orb draws" speaking jarvis_capture_look
  jarvis_capture_tip "$1-speaking"
  if [[ $hide_show == true ]]; then
    jarvis_capture_menu orb "Hide Jarvis"
    jarvis_capture_hidden
    expect_poll "the hidden reply remains speaking" speaking jarvis_capture_state phase
    jarvis_capture_tip "$1-hidden-speaking"
    jarvis_capture_menu bar "Show Jarvis"
    jarvis_capture_shown
  fi
  jarvis_capture_stop
  expect "the real typed-turn entry starts the held request" ok ipc vgs.jarvis invoke say "Show a confirmation"
  expect_poll "the held-request turn thinks" thinking jarvis_capture_state phase
  : >"$gates/approve-action"
  expect_poll "the scripted request is held" held jarvis_capture_state approval
  expect_poll "the real held-request view draws" confirming jarvis_capture_look
  expect_poll "the held-request frame is acknowledged" drawn jarvis_capture_state approvalDrawn
  take "jarvis-states-$1-held"
  if [[ $hide_show == true ]]; then
    jarvis_capture_menu bar "Hide Jarvis"
    jarvis_capture_hidden
    expect_poll "the hidden request retains its acknowledged frame" drawn jarvis_capture_state approvalDrawn
    take "jarvis-states-$1-hidden-held"
    jarvis_capture_menu bar "Show Jarvis"
    jarvis_capture_shown
  fi
  jarvis_capture_stop
  expect "Jarvis's voice unmutes for the fault view" ok ipc vgs.jarvis invoke voice-mute ''
  jarvis_capture_intent talk-down
  expect_poll "the fault fixture first owns a capture" open jarvis_capture_state capture
  : >"$gates/device-lost"
  expect_poll "the scripted device loss reaches the fault view" error jarvis_capture_state phase
  expect_poll "the fault orb draws" error jarvis_capture_look
  jarvis_capture_tip "$1-fault"
  if [[ $hide_show == true ]]; then
    jarvis_capture_menu bar "Hide Jarvis"
    jarvis_capture_hidden
    expect_poll "the hidden fault remains active" error jarvis_capture_state phase
    expect_poll "the hidden fault keeps its recovery link, View log and Send to agent" 3 ipc smoke layerItemsWith vgs.jarvis LinkText visible true
    jarvis_capture_tip "$1-hidden-fault"
    jarvis_capture_menu bar "Show Jarvis"
    jarvis_capture_shown
  fi
  expect "Jarvis disables after state images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the state capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_asks_restore
  cp -- "$saved/daemon" "$plugin/backend/jarvisd.js"
  cp -- "$saved/engine" "$plugin/backend/ChainedEngine.js"
  cp -- "$saved/service" "$plugin/Service.qml"
  rm -f -- "$plugin/backend/scripted-fixture.js" "$home/.local/state/vgshell/jarvis/voice-mute.json"
  if [[ $hide_show == true ]]; then
    if [[ -f $saved/hidden ]]; then
      cp -p -- "$saved/hidden" "$home/.local/state/vgshell/jarvis/hidden.json"
    else
      rm -f -- "$home/.local/state/vgshell/jarvis/hidden.json"
    fi
  fi
  user_config_restore "$saved/config"
  expect "the state capture restores its configuration" ok ipc shell reloadConfig
  tree_rescan "the Jarvis state capture sources are restored"
  expect "the stock daemon enables for its not-set-up view" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the stock daemon answers for its not-set-up view" ready jarvis_started
  close_notices
  expect_poll "the stock daemon reports its unconfigured gate" unconfigured jarvis_capture_state gateReason
  jarvis_capture_tip "$1-not-set-up"
  expect "Jarvis disables after its not-set-up view" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the stock capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_restore_requirements
}

# Present only Service.taskAnswer's notification for a synthetic result.
# This calls no task stop, lookup, open, wire request or session command.
scene_jarvis-task-ending() { # MODE
  local shot_name="jarvis-task-ending-$1"
  jarvis_setup_requirements || return
  rescan "the task-ending capture requirement stand-ins are scanned"
  notes_on "Jarvis task-ending notice"
  expect "Jarvis enables for its task-ending notice" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the task-ending notice service answers" ready jarvis_started
  close_notices
  notes_clear "Jarvis task-ending notice"
  jarvis_task_ending_cards() {
    ipc smoke layerItems vgs.notifications NotificationCard summary,body | py_reply 'import json,sys
rows=[row for row in json.load(sys.stdin) if row[2].get("summary")=="Coding task not stopped"]
print(len(rows) if all(isinstance(row[2].get("body"),str) and row[2]["body"] for row in rows) else "unreadable")'
  }
  expect "the production task-answer notice handler is called" "" ipc smoke invokeInstanceArgs service vgs.jarvis taskAnswer '{"args":[{"answer":"daemon-ending","task":"fixture"}]}'
  expect_poll "the production task-ending notice is drawn" 1 jarvis_task_ending_cards
  ipc smoke layerItems vgs.notifications NotificationCard summary,body >"$SHOT_DIR/$shot_name-state.json" || return
  take "$shot_name"
  expect "Jarvis disables after its task-ending notice" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the task-ending capture daemon is gone" absent ipc smoke jarvisProcess
  notes_off "Jarvis task-ending notice"
  jarvis_restore_requirements
}

scene_jarvis-shell-tools() { # MODE
  jarvis_setup_requirements || return
  rescan "the shell-tools capture requirement stand-ins are scanned"
  expect "Jarvis enables for the shell-tools hint" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the shell-tools capture service answers" ready jarvis_started
  close_notices
  expect "Settings opens for the shell-tools hint" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for the shell-tools hint" 1 settings_count
  expect "Settings opens the Jarvis page for the shell-tools hint" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown for the shell-tools hint" '"vgs.jarvis"' settings_page
  page_details
  expect "the production shell-tools status handler publishes" true ipc smoke invokeInstanceArgs service vgs.jarvis shellStatus '{"args":[{"kind":"unavailable","reason":"public-runtime"}]}'
  jarvis_label_shot "jarvis-shell-tools-$1" "$(jarvis_status_label shell)" 96
  page_state_record "jarvis-shell-tools-$1" "$1" vgs.jarvis
  settings_close
  expect "Jarvis disables after the shell-tools hint" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the shell-tools capture daemon is gone" absent ipc smoke jarvisProcess
  jarvis_restore_requirements
}

# A turn whose reply stream breaks off, in an open conversation, twice: the
# scripted wire driver's stream-failed gate fails the waiting response, and
# the daemon's real chained engine judges the cause. Each failure is shot
# as the bubble and the bar tooltip show it. On a tree that restarts Jarvis
# after such a failure, the restart's notification card and, after its
# action, the console's Problems list are shot first, while the timed toast
# shows, then the bubble's restart line; a tree without them shows the first
# fault and then, after the Talk press that clears it, the second.
scene_jarvis-voice-account() { scene_jarvis-restart "$1" account; }
scene_jarvis-voice-setup() { scene_jarvis-restart "$1" setup; }
scene_jarvis-restart() { # MODE [SPEECH_FAULT]
  local plugin="$repo/shell/plugins/vgs.jarvis" saved="$sandbox/$scene-$1"
  local gates="$sandbox/$scene-$1-gates" restarts=false problems=false speech_fault="${2:-}" flags=()
  tree_has shell/plugins/vgs.jarvis/WidgetView.js 'function restartNotice(' && restarts=true
  tree_has shell/plugins/vgs.jarvis/Console.qml 'payload.problems === true' && problems=true
  mkdir -- "$saved"
  cp -- "$plugin/backend/jarvisd.js" "$saved/daemon"
  cp -- "$plugin/backend/ChainedEngine.js" "$saved/engine"
  cp -- "$home/.config/vgshell/shell.json" "$saved/config"
  # Each mode's Problems list holds only its own faults: the audit log
  # outlives the shell, so an earlier mode's rows are set aside.
  if [[ -d $home/.local/state/vgshell/jarvis/audit ]]; then
    mv -- "$home/.local/state/vgshell/jarvis/audit" "$saved/audit"
  fi
  jarvis_setup_requirements
  jarvis_asks_fixture "$checkout"
  # Talk opens a conversation that listens between turns.
  user_config_write python3 - "$home/.config/vgshell/shell.json" "$plugin/manifest.json" <<'PYOPEN'
import json,sys
from pathlib import Path
value = json.loads(Path(sys.argv[1]).read_text())
manifest = json.loads(Path(sys.argv[2]).read_text())
assert "holdToTalk" in manifest["settings"]
next(r for r in value["plugins"] if r["id"] == "vgs.jarvis")["holdToTalk"] = False
print(json.dumps(value))
PYOPEN
  expect "the restart capture selects its fixture Home and open conversations" ok ipc shell reloadConfig
  [[ -z $speech_fault ]] || flags+=(--duplex)
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" "$plugin/backend/jarvisd.js" "$gates" --mapped-indicator "${flags[@]}"
  "$node_bin" "$checkout/scripts/fixtures/jarvis/scripted.js" --chained-engine "$plugin/backend/ChainedEngine.js"
  tree_rescan "the Jarvis restart capture fixtures are scanned"
  notes_on "Jarvis restart shots"
  expect "Jarvis enables for restart images" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "Jarvis is placed for restart images" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis restart capture daemon answers" ready jarvis_started
  close_notices
  jarvis_asks_ready
  jarvis_asks_control --seed 0
  expect "the empty asks fixture refreshes for restart images" ok jarvis_asks_refresh
  expect_poll "the empty asks publication is ready for restart images" '[0, 0]' jarvis_asks_read counts
  jarvis_restart_state() { # phase|REGION
    ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)["status"].get("detail")
if d is None: print("pending")
elif sys.argv[1]=="phase": print(d["phase"])
elif sys.argv[1]=="fault": print(d["state"]["fault"]["kind"]+":"+d["state"]["fault"].get("category", "none"))
else: print(d["state"].get(sys.argv[1], {}).get("kind", "absent"))' "$1"
  }
  jarvis_restart_problems() {
    ipc smoke itemValues window vgs.jarvis Label text,visible | py_reply 'import json,sys
print(json.dumps(sorted(r.get("text") for r in json.load(sys.stdin) if r.get("visible") and r.get("text") == "The reply from the AI model stopped too early.")))'
  }
  # The restart's notification card is drawn once its layer holds it.
  jarvis_restart_card_drawn() {
    ipc smoke layerItems vgs.notifications NotificationCard summary | py_reply 'import json,sys
print(sum(v["summary"] == "VGS restarted Jarvis" for _, _, v in json.load(sys.stdin)) == 1 and "true" or "false")'
  }
  jarvis_restart_tip() { # NAME
    hover_widget "Jarvis's restart tooltip is reached" vgs.jarvis || return 1
    expect_poll "Jarvis's restart tooltip opens" true tooltip_opened vgs.jarvis
    take_posed "jarvis-restart-$1"
    park_pointer
    expect_poll "Jarvis's restart tooltip closes" false tooltip_opened vgs.jarvis
  }
  # jarvis_restart_fail ORDINAL: one user turn in the listening
  # conversation, whose reply stream then breaks off.
  jarvis_restart_fail() {
    expect_poll "the $1 turn's capture is open" open jarvis_restart_state capture
    : >"$gates/final"
    expect_poll "the $1 turn thinks" thinking jarvis_restart_state phase
    : >"$gates/stream-failed"
  }
  expect "Jarvis receives Talk for the restart images" "" ipc smoke invokeInstance service vgs.jarvis intent talk-down
  if [[ -n $speech_fault ]]; then
    expect_poll "the scripted voice opens" open jarvis_restart_state speech
    : >"$gates/speech-$speech_fault"
    expect_poll "the voice failure stops the conversation" error jarvis_restart_state phase
    expect_poll "the voice failure keeps its origin and category" "voice-connection:$speech_fault" jarvis_restart_state fault
    expect "the voice failure does not restart" none jarvis_restart_state restart
    ipc smoke jarvisProcess >"$SHOT_DIR/$scene-$1-state.json" || return
    record_item "$scene-$1" "$(control_box vgs:layer vgs.jarvis GlassSurface objectName textCard)"
    take "$scene-$1"
  else
    jarvis_restart_fail first
    if [[ $restarts == true ]]; then
      expect_poll "the first failure restarts Jarvis" restarted jarvis_restart_state restart
      expect_poll "the restarted conversation listens again" open jarvis_restart_state capture
      # The card is shot and acted on while its timed toast shows.
      expect_poll "the restart notification's card is drawn" true jarvis_restart_card_drawn
      take "jarvis-restart-$1-card"
      expect "the restart notification's action runs" ok notes invoke-latest
      expect_poll "the restart notification leaves" 0 notes_on_screen
      if [[ $problems == true ]]; then
        expect_poll "the action opens the console" 1 window_count Jarvis
        expect_poll "the console shows only its Problems list" '"Problems"' ipc smoke readShownDescendant window vgs.jarvis ResultsFilter currentText
        expect_poll "the Problems list holds the restart's record" '["The reply from the AI model stopped too early."]' jarvis_restart_problems
        park_pointer
        take_posed "jarvis-restart-$1-problems"
        expect "the restart console hides" ok ipc shell hide window vgs.jarvis
        expect_poll "the restart console is gone" 0 window_count Jarvis
      fi
    else
      expect_poll "the first failure shows its fault" error jarvis_restart_state phase
    fi
    take "jarvis-restart-$1-first"
    jarvis_restart_tip "$1-first-tooltip"
    if [[ $restarts != true ]]; then
      # The fault holds until a Talk press, which starts the next conversation.
      expect "Jarvis receives the Talk press that clears the fault" "" ipc smoke invokeInstance service vgs.jarvis intent talk-down
    fi
    jarvis_restart_fail second
    expect_poll "the second failure shows its fault" error jarvis_restart_state phase
    [[ $restarts != true ]] || expect_poll "the second failure spends the restart" spent jarvis_restart_state restart
    take "jarvis-restart-$1-second"
    jarvis_restart_tip "$1-second-tooltip"
  fi
  expect "Jarvis disables after restart images" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "the restart capture daemon is gone" absent ipc smoke jarvisProcess
  notes_off "Jarvis restart shots"
  jarvis_asks_restore
  cp -- "$saved/daemon" "$plugin/backend/jarvisd.js"
  cp -- "$saved/engine" "$plugin/backend/ChainedEngine.js"
  rm -f -- "${plugin:?}/backend/scripted-fixture.js"
  rm -rf -- "${home:?}/.local/state/vgshell/jarvis/audit"
  if [[ -d $saved/audit ]]; then
    mv -- "$saved/audit" "$home/.local/state/vgshell/jarvis/audit"
  fi
  user_config_restore "$saved/config"
  expect "the restart capture restores its configuration" ok ipc shell reloadConfig
  jarvis_restore_requirements
  tree_rescan "the stock Jarvis files are scanned after restart images"
  jarvis_notice_close
}

# Voice's Keys section on its Settings page, with Voice on so each row
# reads the description its shortcut registered; voxtype stays absent, so
# nothing records. Then the pointer on the first key's info icon, on a
# tree whose Keys rows draw one: a form row's info icon opens no tooltip,
# and an older tree's has the tooltip delay to open in.
voice_keys_first="Start or stop dictation"
voice_keys_section() { settings_section Keys KeyField "Dictate while held"; }
voice_key_shown() {
  local box
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings KeyField "$voice_keys_first")" || return
  [[ $box == \[* ]] && echo shown || echo absent
}
scene_voice-keys() { # MODE
  local section start x y
  expect "enabling vgs.voice for its keys is allowed" ok ipc shell setPluginEnabled vgs.voice true
  expect_poll "vgs.voice is built for its keys" True record_exists vgs.voice
  for _ in $(seq 1 10); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for Voice's keys" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Voice's keys" 1 settings_count
  expect "the window opens the Voice page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.voice
  expect_poll "the Voice page is shown" '"vgs.voice"' settings_page
  expect_poll "the Voice page's first key reads its description" shown voice_key_shown
  if section="$(voice_keys_section)"; then
    read -r start _ _ <<<"$section"
    settings_scroll_to "$((start - 16))" || fail "the scroll to Voice's Keys section failed"
    take "voice-keys-$1"
  else
    fail "Voice's Keys section is unreadable: $section"
  fi
  # The icon draws no text, so hover_on's text reading cannot find it; the
  # pointer goes to its centre.
  if [[ $(ipc smoke windowGeometry "$settings_kind" vgs.settings InfoButton "About $voice_keys_first") == \[* ]]; then
    if read -r x y < <(window_point "$settings_surface" "$settings_kind" vgs.settings InfoButton "About $voice_keys_first") && hover "$((x - 4))" "$y" && hover "$x" "$y"; then
      for _ in $(seq 1 10); do [[ $(shot_chrome_read) == tooltip ]] && break; sleep 0.2; done
      take_posed "voice-keys-$1-info"
    else
      fail "the pointer could not reach the first key's info icon"
    fi
  else
    ok "the tree draws no info icon on Voice's keys"
  fi
  park_pointer
  settings_close
  expect "disabling vgs.voice after its keys is allowed" ok ipc shell setPluginEnabled vgs.voice false
  expect_poll "vgs.voice is gone after its keys" False record_exists vgs.voice
}

# The Jarvis page's row actions, the daemon ready over the J09 world as the
# settings scene enables it: the Settings tab's Setup section, then two
# places of the Details tab whose status lines offer a step, the Browser
# driver line and the AI model section. Each shot puts its anchor `margin`
# px under the scroll area's top through the probe's scrollTo, so the
# pointer never crosses the page and a tree whose rows differ in height
# still draws the anchor at one place.
# jarvis_anchor TYPE TEXT: the top of the first shown TYPE reading TEXT in
# the page's scroll area's content coordinates.
jarvis_anchor() {
  local area box
  area="$(settings_scroll)" && [[ $area == \{* ]] || { echo "area=${area:-unread}"; return 1; }
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings "$1" "$2")" && [[ $box == \[* ]] || { echo "anchor=${box:-unread}"; return 1; }
  python3 -c 'import json,sys
a, b = (json.loads(v) for v in sys.argv[1:3])
print(int(b[1] - a["bar"][1] + a["contentY"]))' "$area" "$box"
}
# jarvis_anchor_shot NAME TYPE TEXT [MARGIN]: the page scrolled to MARGIN
# pixels, 12 by default, above TYPE TEXT, taken.
jarvis_anchor_shot() {
  local top margin="${4:-12}"
  if top="$(jarvis_anchor "$2" "$3")"; then
    ipc smoke scrollTo "$settings_kind" vgs.settings "$((top - margin))" >/dev/null || fail "the scroll to the Jarvis page's $3 failed"
    park_pointer
    take "$1"
  else
    fail "the Jarvis page's $3 is unreadable: $top"
  fi
}
# jarvis_label_shot NAME TEXT [MARGIN]: jarvis_anchor_shot at a row's
# label by its displayed words, whichever control draws them: a Label, or
# an InfoButton where the row's entry carries `info`.
jarvis_label_shot() { jarvis_anchor_shot "$1" DisplayedText "$2" "${3:-12}"; }
# A constructed row can still lie below the clip. Read its label against
# the shown Settings scroll area before framing the shot.
jarvis_setting_shown() { # LABEL
  local area box
  area="$(settings_scroll)" && [[ $area == \{* ]] || { printf 'area=%s\n' "${area:-unread}"; return 1; }
  box="$(ipc smoke shownWindowGeometry "$settings_kind" vgs.settings DisplayedText "$1")" || return
  [[ $box == \[* ]] || { printf 'label=%s\n' "$box"; return 0; }
  python3 -c 'import json,sys
a, b = (json.loads(v) for v in sys.argv[1:])
top = a["bar"][1]
print("shown" if b[2] > 0 and b[3] > 0 and b[1] >= top - 0.5 and b[1] + b[3] <= top + a["height"] + 0.5 else "outside " + sys.argv[2])' "$area" "$box"
}
# The page-link route builds a deep row before revealing it, as it does for
# a user who follows a link into a Settings section.
jarvis_reveal_setting() { # KEY LABEL
  local before="$failures"
  expect "the Jarvis page opens at $2" ok ipc smoke invokeInstanceArgs "$settings_kind" vgs.settings openPage "{\"args\":[\"vgs.jarvis\",\"Settings/$1\"]}"
  [[ $failures == "$before" ]] || return 1
  shots_baseline_safety expect_poll "the Jarvis page shows $2 in view" shown jarvis_setting_shown "$2" &&
    [[ $failures == "$before" ]]
}
# The label of the tree's input step on the Setup tab: its checklist entry
# where the tree has one, else the input reader's own row.
jarvis_input_label() {
  python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["status"]; print(s.get("setupInput", s["input"])["label"])' "$repo/shell/plugins/vgs.jarvis/manifest.json"
}
# Whether the Setup tab draws its steps: the required AI model and Voice
# rows by manifest key, once each with a chip.
jarvis_setup_drawn() { ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys; t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []; print(all([x["key"] for x in r if x["chips"]].count(k) == 1 for k in ("setupModel", "setupVoice")))'; }
jarvis_ships_backups() { grep -q '"fallbacks"' "$repo/shell/plugins/vgs.jarvis/manifest.json"; }
jarvis_backups_drawn() { ipc smoke invokeInstance "$settings_kind" vgs.settings listItems '{"id":"vgs.jarvis","key":"fallbacks"}' | py_reply 'import json,sys; t=sys.stdin.read(); print(t!="absent" and len(json.loads(t)) == 2)'; }
jarvis_brain_choice_ids() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
rows=json.load(sys.stdin)
row=next((p for p in rows if p["id"]=="vgs.jarvis"), None)
choices=[] if row is None else row.get("settingChoices", {}).get("brain", [])
values=[c["value"] for c in choices if c.get("value") and "(unavailable)" not in c.get("label", "")]
print("\n".join(values[:2]) if len(values) >= 2 else "waiting")'
}
jarvis_brain_choices_ready() {
  local choices
  choices="$(jarvis_brain_choice_ids)" || return
  [[ $choices != waiting ]] && echo True || echo False
}
jarvis_cause_status_rows() { # CAUSE PHASE
  "$node_bin" - "$repo" "$1" "$2" <<'JS'
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const [repo, cause, phase] = process.argv.slice(2);
const { load } = require(path.join(repo, "bin/lib/qml-library.js"));
const PageReference = load(path.join(repo, "shell/Commons/PageReference.js"));
const lib = file => load(file, { "qs.Commons 1.0": { PageReference } });
function literal(source, pattern, label) {
  const match = source.match(pattern);
  if (!match) throw new Error("missing " + label);
  return match[1];
}
const gate = lib(path.join(repo, "shell/plugins/vgs.jarvis/SetupGate.js"));
const session = lib(path.join(repo, "shell/plugins/vgs.jarvis/Session.js"));
const service = fs.readFileSync(path.join(repo, "shell/plugins/vgs.jarvis/Service.qml"), "utf8");
const readyText = literal(service, /publish\("info", message\.daemon === "locked" \? "Jarvis is locked; microphone is off" : "([^"]+)"\)/, "ready literal");
const audioReady = literal(service, /StatusPublication\.write\(shell\.status, "audio", \{ tone: "ok", text: "([^"]+)" \}\)/, "audio literal");
const rows = [["audio", { tone: "ok", text: audioReady }]];
function detail(gate) {
  const state = JSON.parse(JSON.stringify(session.initial()));
  state.gate = gate;
  return { phase: session.phaseOf(state), seq: 1, state };
}
// The steps as Service.qml's publishSetup words them: the Voice step
// declares named actions, so the judge refuses readiness's boolean on it.
// voiceStep keeps the last Voice step value, which shapes Local voice.
let voiceStep = null;
function addSetup(answer, check) {
  const values = gate.readiness(answer, { kind: "empty" });
  values.setupVoice = gate.voiceCheck(values.setupVoice, check);
  voiceStep = values.setupVoice;
  for (const key of ["setup", "setupHome", "setupVoice", "setupModel"]) rows.push([key, values[key]]);
}
function addReady(answer, gateValue) {
  const planted = detail(gateValue || { kind: "up" });
  rows.push(["daemon", { tone: "info", text: readyText }], ["detail", planted]);
  addSetup(answer, planted.state.check);
}
if (phase === "before") {
  if (cause === "speech=local-ready-timeout" || cause === "setup=probe-timeout") addReady({ kind: "answered", causes: [] }, { kind: "up" });
  else {
    const danger = literal(service, /publish\("danger", "([^"]+)"\)/, "old danger literal");
    rows.push(["detail", null], ["daemon", { tone: "danger", text: danger }]);
    addSetup({ kind: "stopped" }, null);
  }
} else if (cause === "speech=local-ready-timeout" || cause === "setup=probe-timeout") {
  addReady({ kind: "answered", causes: [cause] }, cause === "speech=local-ready-timeout" ? { kind: "down", reason: "unconfigured" } : { kind: "up" });
  if (cause === "setup=probe-timeout") {
    const manifest = JSON.parse(fs.readFileSync(path.join(repo, "shell/plugins/vgs.jarvis/manifest.json"), "utf8"));
    // The row as Service.qml shapes LocalRuntime's reading: the sandbox
    // keeps the manifest's default voice, Local.
    rows.push(["localRuntime", gate.localVoiceStep(gate.checkFailure("timeout", manifest.status.localRuntime), "local", voiceStep)]);
  }
} else {
  rows.push(["detail", null], ["daemon", gate.startStatus(cause, false)]);
  addSetup({ kind: "problem", cause }, null);
  // The held provider drops the service's own republish of the Local voice
  // row, so the scene shapes it beside the planted Voice step, from
  // setup-local's reading in the sandbox, which has no local voice.
  rows.push(["localRuntime", gate.localVoiceStep({ tone: "warning", text: "Not set up", action: true }, "local", voiceStep)]);
}
for (const [key, value] of rows) console.log(key + "\t" + JSON.stringify(value));
JS
}
jarvis_plant_cause() { # CAUSE PHASE
  local rows key value reply failed=0
  rows="$(jarvis_cause_status_rows "$1" "$2")" || return
  while IFS=$'\t' read -r key value; do
    reply="$(ipc smoke heldStatusSet "$key" "$value")" || reply=unread
    [[ $reply == ok ]] || { printf '%s=%s\n' "$key" "$reply"; failed=1; }
  done <<<"$rows"
  [[ $failed == 0 ]] && echo ok || return 1
}
# The target revision's own Home refusal value, through its held provider.
# The old revision ignores the path argument and offers its original hint.
jarvis_plant_home_cause() { # CAUSE
  local rows key value reply failed=0
  rows="$(node - "$repo" "$1" "$home/Screenshot Home" <<'JSHOME'
const path = require("node:path");
const [tree, cause, home] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const values = gate.readiness({ kind: "answered", causes: [cause] }, { kind: "ready", path: home });
for (const key of ["setup", "setupHome"]) console.log(key + "\t" + JSON.stringify(values[key]));
JSHOME
)" || return 1
  while IFS=$'\t' read -r key value; do
    reply="$(ipc smoke heldStatusSet "$key" "$value")" || reply=unread
    [[ $reply == ok ]] || { printf '%s=%s\n' "$key" "$reply"; failed=1; }
  done <<<"$rows"
  [[ $failed == 0 ]] && echo ok || return 1
}
# The console's Chat tab over an unavailable forwarding route, in the
# selected revision's own drawing of that reading.
jarvis_reach_drawn() {
  ipc smoke itemTexts window vgs.jarvis QQuickText | py_reply 'import json,sys; print(any(t.startswith("Jarvis cannot forward requests") for row in json.load(sys.stdin) for t in row))'
}
scene_jarvis-reach() { # MODE
  expect "Jarvis enables for the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "Jarvis answers for the forwarding warning" ready jarvis_started
  expect "the Jarvis status provider is held for the forwarding warning" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "the unavailable route publishes" ok ipc smoke heldStatusSet mainReach '{"kind":"unavailable","host":"","cause":"no-home"}'
  expect "the Jarvis console summons for the forwarding warning" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps for the forwarding warning" 1 window_count Jarvis
  expect_poll "the Jarvis console draws the forwarding warning" True jarvis_reach_drawn
  park_pointer
  take_posed "jarvis-reach-$1-unavailable"
  expect "the Jarvis console hides after the forwarding warning" ok ipc shell hide window vgs.jarvis
  expect "Jarvis disables after the forwarding warning" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "Jarvis is gone after the forwarding warning" absent ipc smoke jarvisProcess
}
# Each Home repair state uses the selected revision's own status rules:
# a partial package kendex installed (home), one kendex never installed
# (setup), a failed Repair and a completed one, and a failed Repair beside
# a Done step with an unknown drift reading and with none. A revision with
# no repair result formatter keeps its one refusal. A tree with the
# Jarvis package row (SetupGate.packageStep) draws the drift reading and a
# failed Update's cause on that row and leaves the Done Home folder step
# clear; an older tree draws both on the Home folder step.
scene_jarvis-home-repair() { # MODE
  local state rows key value name
  local -a home_states=(home setup failed complete done-failed-unknown done-failed-none)
  # A partial package kendex never installed has its own route only in a
  # tree with the Home folder step's Set up; before it, that state draws
  # the Repair view the home state already shows.
  grep -q '^function homeSetupStep' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" || home_states=(home failed complete done-failed-unknown done-failed-none)
  # A tree before the drift reading draws no drift line, so its two
  # Done-plus-failed states are one view: capture it once, as
  # done-failed-unknown, which both after states pair with.
  local package=false
  grep -q '^function packageStep' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && package=true
  if ! "$package" && ! grep -q '^function homeDrift' "$repo/shell/plugins/vgs.jarvis/SetupGate.js"; then
    local -a drawn=()
    for state in "${home_states[@]}"; do [[ $state == done-failed-none ]] || drawn+=("$state"); done
    home_states=("${drawn[@]}")
  fi
  # The older revision has one package-refusal view for all three cases.
  # Capture that distinct view once; all after cases pair with this before.
  if ! node - "$repo" <<'JSHOMEVERSION'
const path = require("node:path"), tree = process.argv[2];
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
process.exit(typeof load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } }).homeRepairResult === "function" ? 0 : 1);
JSHOMEVERSION
  then home_states=(home complete); fi
  expect "Jarvis enables for Home repair views" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "Jarvis answers for Home repair views" ready jarvis_started
  expect "the Jarvis status provider is held for Home repair views" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "Settings opens Jarvis for Home repair views" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for Home repair views" 1 settings_count
  expect "Settings selects Jarvis for Home repair views" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "Settings shows Jarvis for Home repair views" '"vgs.jarvis"' settings_page
  page_setup
  for state in "${home_states[@]}"; do
    rows="$(node - "$repo" "$state" "$home/Screenshot Home" <<'JSHOMEREPAIR'
const path = require("node:path");
const [tree, state, folder] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const done = state === "complete" || state.startsWith("done-failed-");
const home = { kind: "ready", path: folder, repair: { kind: state === "setup" ? "setup" : "home", folder,
    lastRepair: state === "failed" || state.startsWith("done-failed-") ? { kind: "failed", cause: "refresh-failed", code: 1 } : null } };
const values = gate.readiness({ kind: "answered", causes: done ? [] : ["home=package"] }, home, home);
// The step as Service.qml composes it: the daemon's home-drift message for
// the home its homes message names (Home.relativeHome's `~/path` form),
// then the drift line, then the last run's cause. A tree before the drift
// reading has neither function and draws the run's cause alone.
const reading = state === "done-failed-unknown" ? "unknown" : "none";
const relative = "~/" + path.basename(folder);
const kind = typeof gate.driftKind === "function"
    ? gate.driftKind(reading === "none" ? null : { home: relative, drift: { kind: reading } }, relative) : reading;
if (typeof gate.packageStep === "function") {
    // The Jarvis package row beside a Done Home folder step, which keeps no
    // run's cause; a home that is not set up shows no package row.
    values.setupHome = gate.homeRepairResult(values.setupHome, home);
    values.setupPackage = gate.homeRepairResult(gate.packageStep(kind, values.setupHome.tone === "ok", null), home);
} else {
    if (typeof gate.homeDrift === "function") values.setupHome = gate.homeDrift(values.setupHome, kind);
    if (typeof gate.homeRepairResult === "function") values.setupHome = gate.homeRepairResult(values.setupHome, home, kind);
}
for (const key of ["setup", "setupHome", "setupPackage"]) if (values[key] !== undefined) console.log(key + "\t" + JSON.stringify(values[key]));
JSHOMEREPAIR
)" || { fail "Home repair state $state is unreadable"; continue; }
    while IFS=$'\t' read -r key value; do
      expect "the Home repair $state $key value publishes" ok ipc smoke heldStatusSet "$key" "$value"
    done <<<"$rows"
    name="jarvis-home-repair-$1-$state"
    # A Done step sorts after the open ones, below the first screen, so its
    # shot anchors on the step's own label; a tree with the Jarvis package
    # row frames that row, which carries the drift reading and the run.
    case $state in
      complete|done-failed-*)
        if "$package"; then jarvis_label_shot "$name" "$(jarvis_status_label setupPackage)" 96
        else jarvis_label_shot "$name" "$(jarvis_status_label setupHome)" 96; fi ;;
      *) jarvis_anchor_shot "$name" SectionHeader Setup ;;
    esac
    clone_record "$name" settings
    page_state_record "$name" "$1" vgs.jarvis
  done
  settings_close
  expect "Jarvis disables after Home repair views" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "Jarvis is gone after Home repair views" absent ipc smoke jarvisProcess
}
# The Providers and keys list and the Apps and local models list over
# stand-in keys and apps, as the selected tree's own words draw them
# (AccountStatus.keyRows and appRows): a key in use by the AI model that a
# Check answered, one whose Check failed, a speech key no Check answers and
# one another app saved, each a reference to no real key. One line per
# status key, KEY TAB JSON, for heldStatusSet.
jarvis_key_list_rows() {
  "$node_bin" - "$repo" <<'JSKEYS'
const path = require("node:path");
const plugin = path.join(process.argv[2], "shell/plugins/vgs.jarvis");
const words = require(path.join(plugin, "AccountStatus.js"));
const providers = require(path.join(plugin, "AccountProviders.js"));
const at = Date.UTC(2026, 10, 20, 12);
const key = (id, name, provider, over) => Object.assign({ id, label: name, name, provider,
    providerLabel: providers.PROVIDERS.find(row => row.id === provider).label, own: true, presence: "present",
    model: "", checkable: true, check: { kind: "none" } }, over);
const keys = [
    key("keyring:stand-in-openai", "OpenAI", "openai", { model: "gpt-4.1-nano", check: { kind: "working", at } }),
    key("keyring:stand-in-work", "Work", "anthropic", { model: "claude-haiku-4-5", check: { kind: "failed", reason: "http-401", at } }),
    key("keyring:stand-in-eleven", "ElevenLabs", "elevenlabs", { checkable: false }),
    key("keyring:stand-in-shared", "Shared", "openrouter", { own: false, model: "openai/gpt-4.1-nano" })
];
const settings = { brain: "keyring:stand-in-openai", fallbacks: [{ brain: "keyring:stand-in-work", model: "" }],
    voiceAccount: "keyring:stand-in-eleven", voiceProvider: "elevenlabs" };
const apps = [
    { id: "app-claude", label: "Claude Code, owner@example.invalid", value: "present", state: "signed-in", source: "cli", plan: "Max" },
    { id: "app-ollama", label: "Ollama, local", value: "present", state: "found", source: "local", plan: "" }
];
console.log("keyProviders\t" + JSON.stringify(providers.keyProviderChoices()));
console.log("providerKeys\t" + JSON.stringify(words.keyRows(keys, "", settings, providers.cloudVoice("elevenlabs"))));
console.log("apps\t" + JSON.stringify(words.appRows(apps, { kind: "found", partial: "" })));
JSKEYS
}
jarvis_plant_key_list() {
  local rows key value reply failed=0
  rows="$(jarvis_key_list_rows)" || return 1
  while IFS=$'\t' read -r key value; do
    reply="$(held_status_set "$key" "$value")" || reply=unread
    [[ $reply == ok ]] || { printf '%s=%s\n' "$key" "$reply"; failed=1; }
  done <<<"$rows"
  [[ $failed == 0 ]] && echo ok || return 1
}
# Whether the key editor draws on the page.
jarvis_key_form_drawn() { ipc smoke itemTexts "$settings_kind" vgs.settings RowsEditor | py_reply 'import json,sys; t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []; print(any("Key name" in row for row in r))'; }
scene_jarvis-setup() { # MODE
  local accounts_before="$sandbox/jarvis-backups-accounts-before"
  if jarvis_ships_backups; then
    jarvis_backup_choice_accounts plant "$accounts_before"
  fi
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
  # Jarvis requires wlrctl, which the shell finds absent, so enabling it
  # raises its requirement notice, which closes before the shots.
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
  expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
  jarvis_label_shot "jarvis-details-$1-status" "Browser driver"
  jarvis_anchor_shot "jarvis-details-$1-model" SectionHeader "AI model"
  page_setup
  expect_poll "the Jarvis Setup section draws its rows" True jarvis_setup_drawn
  jarvis_anchor_shot "jarvis-setup-$1" SectionHeader Setup
  # The browser row under the tree's own label: Browser, or Jarvis Voice
  # browser with its explainer, which the info-dialog scene opens with
  # --info vgs.jarvis:browser.
  jarvis_label_shot "jarvis-setup-$1-browser" "$(jarvis_status_label browser)" 96
  expect "the Jarvis status provider is held for Home refusal shots" held ipc smoke holdStatus service vgs.jarvis
  for home_case in "text|home=text" "skills|guidance=home-skills-too-large"; do
    IFS='|' read -r home_slug home_cause <<<"$home_case"
    expect "the selected revision publishes its $home_slug Home refusal" ok jarvis_plant_home_cause "$home_cause"
    jarvis_anchor_shot "jarvis-setup-$1-home-$home_slug" SectionHeader Setup
  done
  # A tree with the Providers and keys list draws it over stand-in keys,
  # then its Add API key form, which opens no terminal.
  if tree_has shell/plugins/vgs.jarvis/manifest.json '"providerKeys"'; then
    shots_baseline_safety expect "the stand-in key list publishes" ok jarvis_plant_key_list
    jarvis_anchor_shot "jarvis-setup-$1-keys" SectionHeader "Providers and keys"
    shots_baseline_safety expect "Add API key opens the key form" ok settings_act vgs.jarvis providerKeys
    expect_poll "the key form draws" True jarvis_key_form_drawn
    # The form opens under the list, past the list's own view.
    jarvis_label_shot "jarvis-setup-$1-keys-add" "Key name" 96
  fi
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  if jarvis_ships_backups; then
    expect_poll "the Jarvis AI model choice list shows two rows" True jarvis_brain_choices_ready
    jarvis_backups plant
    expect_poll "the Jarvis backup model list shows two rows" True jarvis_backups_drawn
  fi
  jarvis_anchor_shot "jarvis-settings-$1-model" SectionHeader "AI model"
  if jarvis_ships_backups; then
    jarvis_anchor_shot "jarvis-settings-$1-backups" SectionHeader "Backup models"
  fi
  jarvis_backups clear
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  if jarvis_ships_backups; then
    jarvis_backup_choice_accounts restore "$accounts_before"
  fi
  jarvis_voice_states "$1"
}

# The Voice step over a ready local voice: the local speech stand-in, the
# marker of the tree's first declared tier and the world's local-mode at
# ready, with Jarvis's required tools stood in. First voxtype missing, then the smoke's voxtype stand-in on the
# shell's PATH with its dictation model installed, then a microphone check
# the stand-in source wakes. The
# Local voice field lists the tree's own setup-local choices for a machine
# that runs every tier and picks small: its `choices` over that reading,
# in place of the two rows scripts/fixtures/jarvis/prepare.js plants.
# The Voice step's chips, then its offered actions, as setup_rows reads them.
jarvis_voice_step() { ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys; t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []; v=next((x for x in r if x["key"]=="setupVoice"),None); print("absent" if v is None else " / ".join([c[0] for c in v["chips"]] + [b["text"] for b in v["buttons"]]))'; }
jarvis_check_state() { ipc smoke jarvisProcess | py_reply 'import json,sys; d=json.load(sys.stdin)["status"].get("detail"); print(d["state"]["check"]["kind"] if d else "pending")'; }
jarvis_select_list_open() { ipc smoke readMatchingDescendant "$settings_kind" vgs.settings Select currentText "$1" listOpen; }
jarvis_real_tiers() { # TIERS READY
  python3 - "$repo/shell/plugins/vgs.jarvis" "$1" "$2" <<'PY'
import importlib.machinery, importlib.util, json, os, sys
from pathlib import Path
plugin, path, ready = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
loader = importlib.machinery.SourceFileLoader("setup_local", str(plugin / "setup-local"))
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
value = module.measurement().manifest(plugin / "artifacts.json")
answer = module.choices(value, {"gpu": 8192, "ram": 32768, "threads": 16}, ready)
open(path + ".next", "w").write(json.dumps(answer))
os.replace(path + ".next", path)
print(answer["choices"][0]["label"])
PY
}
jarvis_voice_page() { # LABEL
  expect "enabling vgs.jarvis $1 is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello $1" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps $1" 1 settings_count
  expect "the window opens the Jarvis page $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown $1" '"vgs.jarvis"' settings_page
  page_setup
  expect_poll "the Jarvis Setup section draws its rows $1" True jarvis_setup_drawn
}
jarvis_voice_states() { # MODE
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis" world="$sandbox/jarvis-world"
  local tier auto before private_preset="Password managers and private browsing"
  jarvis_setup_requirements || fail "the Jarvis requirement stand-ins are not written"
  tree_rescan "the Jarvis requirement stand-ins are scanned for the voice states"
  mkdir -p -- "$state" "$data/local/venv/bin"
  cp -- "$checkout/scripts/fixtures/jarvis-local-speech/standin.py" "$data/local/venv/bin/python"
  chmod 700 -- "$data/local/venv/bin/python"
  tier="$(python3 -c 'import json,os,sys
tier=next(iter(json.load(open(sys.argv[1]))["tiers"]))
open(sys.argv[3],"w").write(json.dumps({"tier": tier, "data": os.path.realpath(sys.argv[2])}))
open(os.path.join(sys.argv[2],"scenario.json"),"w").write(json.dumps({"start": "ready", "checks": [{"afterFrames": 1}]}))
print(tier)' "$repo/shell/plugins/vgs.jarvis/artifacts.json" "$data/local" "$state/local-ready.json")" || fail "the local voice marker is not written"
  cp -- "$world/local-mode" "$sandbox/voice-states-local-mode" 2>/dev/null || printf 'absent\n' >"$sandbox/voice-states-local-mode"
  cp -- "$world/local-tiers.json" "$sandbox/voice-states-local-tiers" || fail "the planted local tiers are not saved"
  printf 'ready\n' >"$world/local-mode"
  auto="$(jarvis_real_tiers "$world/local-tiers.json" "$tier")" || fail "setup-local's choices are not read"
  # voxtype missing.
  jarvis_voice_page "with voxtype missing"
  expect_poll "the Voice step offers Set up dictation with voxtype missing" "To do / Set up dictation" jarvis_voice_step
  jarvis_anchor_shot "jarvis-setup-$1-voxtype-missing" SectionHeader Setup
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  # voxtype ready.
  voice_stand_ins
  : >"$voice_model_installed"
  rescan "the voxtype stand-in is scanned for the voice states"
  jarvis_voice_page "with voxtype ready"
  expect_poll "the Voice step offers Check microphone with voxtype ready" "To do / Check microphone" jarvis_voice_step
  jarvis_anchor_shot "jarvis-setup-$1-voxtype-ready" SectionHeader Setup
  # The local voice ready: the check the stand-in source wakes.
  expect_poll "the local voice can be checked" ready jarvis_check_state
  expect "Check microphone asks the daemon to start" ok ipc vgs.jarvis invoke check-microphone ''
  expect_poll "the Voice step reads Done after the check" "Done / Check microphone" jarvis_voice_step
  jarvis_anchor_shot "jarvis-setup-$1-local-voice-ready" SectionHeader Setup
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  expect_poll "the Local voice field reads setup-local's pick" false jarvis_select_list_open "$auto"
  jarvis_label_shot "jarvis-settings-$1-local-voice" "Local voice model"
  before="$failures"
  shots_baseline_safety expect "the Local voice field takes keyboard focus" focused \
    ipc smoke invokeInstance "$settings_kind" vgs.settings focusField '{"id":"vgs.jarvis","key":"localTier"}'
  if [[ $failures == "$before" ]]; then
    type_keys -k space || fail "sending Space to the Local voice field failed"
    if [[ $failures == "$before" ]] &&
       shots_baseline_safety expect_poll "the Local voice field opens its list" true jarvis_select_list_open "$auto" &&
       [[ $failures == "$before" ]]; then
      take_posed "jarvis-settings-$1-local-voice-open"
      type_keys -k Escape || fail "sending Escape to the Local voice field failed"
      shots_baseline_safety expect_poll "the Local voice field closes its list" false jarvis_select_list_open "$auto"
    fi
  fi
  if tree_has shell/plugins/vgs.jarvis/manifest.json "\"$private_preset\"" &&
     jarvis_reveal_setting privateWindows "Private windows"; then
    before="$failures"
    if shots_baseline_safety expect_poll "the Private windows field reads its default preset" false jarvis_select_list_open "$private_preset" &&
       [[ $failures == "$before" ]]; then
      jarvis_label_shot "jarvis-settings-$1-private-windows" "Private windows"
    fi
  fi
  park_pointer
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  voice_stand_ins_removed
  rm -f -- "${state:?}/local-ready.json" "${data:?}/local/scenario.json"
  cp -- "$sandbox/voice-states-local-mode" "$world/local-mode"
  cp -- "$sandbox/voice-states-local-tiers" "$world/local-tiers.json" || fail "the planted local tiers are not put back"
  jarvis_restore_requirements
}

# The ElevenLabs voices (VGS-1202) read from a stored key, as a user with
# network reads them: the daemon runs on the sandbox's backend copy, whose
# elevenlabs row names the loopback stand-in
# scripts/fixtures/jarvis/elevenlabs-voices.js, which that copy starts
# inside the daemon's private network namespace. One stored ElevenLabs key
# is planted for the daemon and for the account reader's world, the
# keyring stand-ins answer it present, and Jarvis picks it as the sole key.
# Hearing is the ready local voice of jarvis_voice_states with the
# voxtype stand-in. First the stand-in refuses the key, as ElevenLabs
# refuses a key that may not read voices: the Settings tab's Voice section
# and the Details tab's ElevenLabs voices line. Then it lists the voices:
# the Voice section, the Voice field's list open, and that Details line.
elevenlabs_port=45127
# elevenlabs_line_has TEXT: whether the Details tab's ElevenLabs voices
# line reads TEXT.
elevenlabs_line_has() { ipc smoke itemTexts "$settings_kind" vgs.settings StatusRow | py_reply 'import json,sys; print(any("ElevenLabs voices" in r and sys.argv[1] in r for r in json.load(sys.stdin)))' "$1"; }
elevenlabs_page() { # LABEL
  expect "enabling vgs.jarvis $1 is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello $1" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps $1" 1 settings_count
  expect "the window opens the Jarvis page $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown $1" '"vgs.jarvis"' settings_page
  page_details
}
elevenlabs_off() {
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
}
scene_elevenlabs-voices() { # MODE
  local state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis" world="$sandbox/jarvis-world"
  local backend="$repo/shell/plugins/vgs.jarvis/backend" config="$home/.config/vgshell/shell.json"
  local origin="http://127.0.0.1:$elevenlabs_port" first="My voice (cloned)" field x y
  local saved="$sandbox/elevenlabs-voices-before"
  mkdir -p -- "$saved" "$state" "$data/local/venv/bin"
  cp -- "$backend/Providers.js" "$backend/jarvisd.js" "$config" "$saved/" || fail "the ElevenLabs scene's files are not saved"
  [[ ! -e $state/keys.json ]] || cp -- "$state/keys.json" "$saved/keys.json"
  python3 - "$backend" "$checkout/scripts/fixtures/jarvis/elevenlabs-voices.js" "$elevenlabs_port" "$world/elevenlabs-mode" "$origin" "$state/keys.json" "$world/keys.json" "$config" <<'PY' || fail "the ElevenLabs stand-in is not planted"
import json, os, sys
backend, standin, port, mode, origin, keys, world_keys, config = sys.argv[1:]
providers = os.path.join(backend, "Providers.js")
text = open(providers).read()
needle = 'base: "https://api.elevenlabs.io",'
assert text.count(needle) == 1, "the elevenlabs row's base matches once"
open(providers, "w").write(text.replace(needle, 'base: "%s",' % origin))
with open(os.path.join(backend, "jarvisd.js"), "a") as daemon:
    daemon.write("\nrequire(%s).serve(%s, %s);\n" % (json.dumps(standin), port, json.dumps(mode)))
reference = {"provider": "elevenlabs", "account": "personal", "origin": origin,
             "attributes": {"service": "vgs-jarvis", "provider": "elevenlabs", "account": "personal", "origin": origin}}
for path in (keys, world_keys):
    open(path, "w").write(json.dumps([reference]))
value = json.load(open(config))
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}; value["plugins"].append(row)
row["voiceProvider"] = "elevenlabs"
open(config + ".next", "w").write(json.dumps(value))
os.replace(config + ".next", config)
PY
  expect "deliver the ElevenLabs voice provider" ok ipc shell reloadConfig
  jarvis_setup_requirements || fail "the Jarvis requirement stand-ins are not written"
  voice_stand_ins
  tree_rescan "the Jarvis requirement and voxtype stand-ins are scanned for the ElevenLabs voices"
  cp -- "$checkout/scripts/fixtures/jarvis-local-speech/standin.py" "$data/local/venv/bin/python"
  chmod 700 -- "$data/local/venv/bin/python"
  python3 -c 'import json,os,sys
tier=next(iter(json.load(open(sys.argv[1]))["tiers"]))
open(sys.argv[3],"w").write(json.dumps({"tier": tier, "data": os.path.realpath(sys.argv[2])}))
open(os.path.join(sys.argv[2],"scenario.json"),"w").write(json.dumps({"start": "ready"}))' "$repo/shell/plugins/vgs.jarvis/artifacts.json" "$data/local" "$state/local-ready.json" || fail "the local voice marker is not written"
  cp -- "$world/local-mode" "$saved/local-mode" 2>/dev/null || printf 'absent\n' >"$saved/local-mode"
  printf 'ready\n' >"$world/local-mode"
  # The key refused.
  printf 'refused\n' >"$world/elevenlabs-mode"
  elevenlabs_page "with the ElevenLabs key refused"
  expect_poll "the ElevenLabs voices line reads Could not read voices" True elevenlabs_line_has "Could not read voices"
  jarvis_label_shot "elevenlabs-voices-details-$1-refused" "ElevenLabs voices"
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  jarvis_anchor_shot "elevenlabs-voices-settings-$1-refused" SectionHeader Voice
  elevenlabs_off
  # The voices listed.
  printf 'listed\n' >"$world/elevenlabs-mode"
  elevenlabs_page "with the ElevenLabs voices listed"
  expect_poll "the ElevenLabs voices line reads 6 voices" True elevenlabs_line_has "6 voices"
  jarvis_label_shot "elevenlabs-voices-details-$1-listed" "ElevenLabs voices"
  settings_tab_click Settings || fail "the click on the Settings tab failed"
  expect_poll "the Jarvis page shows Settings" 0 settings_tab
  expect_poll "the Voice field reads the account's first voice" false jarvis_select_list_open "$first"
  jarvis_anchor_shot "elevenlabs-voices-settings-$1-listed" SectionHeader Voice
  if field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"vgs.jarvis","key":"voice"}')" && [[ $field == \[* ]] \
    && read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); h=json.loads(sys.argv[2]); print(json.dumps([r[0] + r[2] - 40, r[1], 40, h]))' "$field" "$(ipc smoke themeValue row.height)")") \
    && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the Voice field opens its list" true jarvis_select_list_open "$first"
    take_posed "elevenlabs-voices-settings-$1-open"
    type_keys -k Escape || fail "sending Escape to the Voice field failed"
    expect_poll "the Voice field closes its list" false jarvis_select_list_open "$first"
  else
    fail "the Voice field is unreadable: ${field:-}"
  fi
  park_pointer
  elevenlabs_off
  voice_stand_ins_removed
  cp -- "$saved/Providers.js" "$saved/jarvisd.js" "$backend/"
  cp -- "$saved/shell.json" "$config"
  expect "deliver the settings from before the ElevenLabs voices" ok ipc shell reloadConfig
  rm -f -- "${state:?}/keys.json" "${state:?}/local-ready.json" "${data:?}/local/scenario.json" "${world:?}/keys.json" "${world:?}/elevenlabs-mode"
  [[ ! -e $saved/keys.json ]] || cp -- "$saved/keys.json" "$state/keys.json"
  cp -- "$saved/local-mode" "$world/local-mode"
  rm -rf -- "${saved:?}"
  jarvis_restore_requirements
}

# The Cloned voice (VGS-1385) for the owner's sheets: the clone reader
# answers from the world's clone-status.json
# (scripts/fixtures/jarvis/prepare.js instruments CloneRuntime.qml), so no
# model, recording or tier is judged. The local
# voice is the Large tier, ready: its marker, the world's local-mode at
# ready and setup-local's own choices for a card its pick takes as Large.
# Details holds the optional Cloned voice state and its action; Settings
# holds its switch. The consent shots run the real tui/clone-voice.sh
# under gum in a kitty, as dictation-setup does, and close it at its first
# question, before any download. The clone setup has no launcher entry,
# so the manager's openTui refuses it as undeclared (listedTuiRequest in
# shell/Core/PluginLogic.js); the scene opens it as the step's button does,
# through the manager's act on the clonedVoiceSetup row, which opens the
# action the row offers. The clone setup's later run and Remove recording
# run over the harness's stand-in terminal, held live (hold_runs) while
# the reader's next answer is written, so the run's end reads it.
clone_ships() { tree_has shell/plugins/vgs.jarvis/manifest.json '"clonedVoiceSetup"'; }
# clone_answer TONE TEXT ACTION RECORDING: setup-local clone status's
# answer, beside a ready Large tier.
clone_answer() {
  python3 - "$sandbox/jarvis-world/clone-status.json" "$@" <<'PY'
import json,os,sys
path,tone,text,action,recording=sys.argv[1:]
open(path+".next","w").write(json.dumps({"tone":tone,"text":text,"action":action,"recording":recording=="true","tierReady":True}))
os.replace(path+".next",path)
PY
}
# clone_large_tiers PATH: setup-local's own choices for a machine whose
# card its pick() takes as Large (GPU_SHARE times large's GPU peak and
# dictation's model, and RAM_SHARE times its RAM peak), with Large ready,
# written to PATH; prints the label the Local voice field then shows.
clone_large_tiers() {
  python3 - "$repo/shell/plugins/vgs.jarvis" "$1" <<'PY'
import importlib.machinery, importlib.util, json, os, sys
from pathlib import Path
plugin, path = Path(sys.argv[1]), sys.argv[2]
loader = importlib.machinery.SourceFileLoader("setup_local", str(plugin / "setup-local"))
spec = importlib.util.spec_from_loader(loader.name, loader)
module = importlib.util.module_from_spec(spec)
loader.exec_module(module)
value = module.measurement().manifest(plugin / "artifacts.json")
answer = module.choices(value, {"gpu": 16384, "ram": 32768, "threads": 16}, "large")
assert answer["pick"] == "large", answer["pick"]
open(path + ".next", "w").write(json.dumps(answer))
os.replace(path + ".next", path)
print(answer["choices"][0]["label"])
PY
}
# clone_setting true|false: the Cloned voice setting in the user's
# shell.json, false as no entry, delivered by a reload.
clone_setting() {
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY' || { fail "the Cloned voice setting is not written"; return; }
import json,os,sys
value=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else {"version": 2}
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
if sys.argv[2]=="true": row["clonedVoice"]=True
else: row.pop("clonedVoice",None)
open(sys.argv[1]+".next","w").write(json.dumps(value))
os.replace(sys.argv[1]+".next",sys.argv[1])
PY
  expect "deliver the Cloned voice setting $1" ok ipc shell reloadConfig
}
# The Cloned voice setting the running daemon's Session holds.
clone_daemon_setting() {
  ipc smoke jarvisProcess | py_reply 'import json,sys
d=json.load(sys.stdin)
detail=d.get("status",{}).get("detail") if isinstance(d,dict) else None
print(json.dumps(detail["state"]["settings"].get("clonedVoice", False)) if isinstance(detail,dict) else "none")'
}
# The tab the tree draws the Cloned voice row on (status_tab): Details
# while the row is a reading, Setup once it is an optional step.
clone_tab=""
clone_page() { page_status vgs.jarvis clonedVoiceSetup || fail "the Cloned voice row's tab is not shown"; }
# clone_step KEY: what the shown tab draws of row KEY, "absent" with no
# such row. A Details reading draws its published text as its chips. A
# Setup step draws its step chip and the published text as a line under
# it, or as its chip while that text warns (Steps.stepView), so it reads
# the service's published text once drawn there, else "undrawn".
clone_step() {
  if [[ $clone_tab != Setup ]]; then
    ipc smoke settingRows "$settings_kind" vgs.settings | py_reply 'import json,sys
t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []
v=next((x for x in r if x["key"]==sys.argv[1]),None)
print("absent" if v is None else " / ".join(c[0] for c in v["chips"]))' "$1"
    return
  fi
  local text
  text="$(jarvis_status_text "$1")" || return 1
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json,sys
t=sys.stdin.read(); r=json.loads(t) if t.startswith("[") else []
v=next((x for x in r if x["key"]==sys.argv[1]),None)
print("absent" if v is None else sys.argv[2] if sys.argv[2] in [c[0] for c in v["chips"]] + v["lines"] else "undrawn")' "$1" "$text"
}
# field_section ID KEY: the Settings section that draws plugin ID's field
# KEY, as its manager row publishes it (PluginLogic.fieldRows `section`),
# "absent" for none.
field_section() {
  ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys
p=next((p for p in json.load(sys.stdin) if p["id"]==sys.argv[1]),None)
f=None if p is None else next((f for f in p["fieldRows"] if f["key"]==sys.argv[2]),None)
print("absent" if f is None or f["section"]=="" else f["section"])' "$1" "$2"
}
# clone_settings_shot NAME: the Settings tab at the section that draws the
# Local voice model field (field_section): Local voice in an older tree,
# Voice in a later one.
clone_settings_shot() {
  local section
  section="$(field_section vgs.jarvis localTier)" && [[ $section != absent ]] ||
    { fail "the Local voice model field's section is unreadable: $section"; return; }
  clone_anchor_shot "$1" SectionHeader "$section"
}
# clone_row_shot MODE STATE: the Cloned voice row where the tree draws it,
# under the Local voice section on Details, or by its own label on Setup,
# where steps sort by their reading.
clone_row_shot() {
  if [[ $clone_tab == Setup ]]; then
    clone_anchor_shot "clone-voice-$1-$2-setup" DisplayedText "$(jarvis_status_label clonedVoiceSetup)" 96
  else
    clone_anchor_shot "clone-voice-$1-$2-details" SectionHeader "Local voice"
  fi
}
# clone_offers LABEL: whether the page shows an enabled RowAction LABEL.
clone_offers() {
  local box
  box="$(ipc smoke windowGeometry "$settings_kind" vgs.settings RowAction "$1")" || return 1
  [[ $box == \[* ]] && echo shown || echo absent
}
clone_world_tool="$(dirname -- "$self")/clone-world.py"
# The world of doubles clone_steps prepares for the mode it runs in.
clone_world=""
clone_tui_windows() { hypr -j clients | py_reply 'import json,sys; print(sum(c["class"] == "org.vgs.tui" and c["mapped"] for c in json.load(sys.stdin)))'; }
clone_tui_floating() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(str(len(c)==1 and c[0]["floating"]).lower())'; }
clone_asking() { [[ -e $sandbox/clone-voice-confirm ]] && echo asking || echo waiting; }
# How many gum confirms the clone setup has asked in this run.
clone_confirms() { if [[ -f $sandbox/clone-voice-confirms ]]; then wc -l <"$sandbox/clone-voice-confirms" | tr -d ' '; else echo 0; fi; }
# The mapped floating terminal's whole hyprctl client entry.
clone_tui_client() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(json.dumps(c[0]) if len(c)==1 else "windows=%d" % len(c))'; }
clone_tui_address() { clone_tui_client | py_reply 'import json,sys; t=sys.stdin.read(); print(json.loads(t)["address"] if t.startswith("{") else "none")'; }
clone_tui_fullscreen() { clone_tui_client | py_reply 'import json,sys; t=sys.stdin.read(); print(json.loads(t)["fullscreen"] if t.startswith("{") else "none")'; }
# The Settings window's address, then the x that puts it at the output's
# right edge, a gutter in.
clone_settings_place() {
  python3 - "$shell_class" "$(hypr -j clients)" "$(hypr -j monitors)" <<'PY'
import json,sys
shell,clients,monitors=sys.argv[1],json.loads(sys.argv[2]),json.loads(sys.argv[3])
s=[c for c in clients if c["mapped"] and c["class"]==shell and c.get("title")=="Plugins"]
if len(s)!=1 or not monitors:
    print("none 0"); raise SystemExit
print(s[0]["address"], monitors[0]["width"]-s[0]["size"][0]-16)
PY
}
# true once the consent terminal and the Settings window do not overlap.
clone_consent_apart() {
  hypr -j clients | py_reply 'import json,sys
clients=json.load(sys.stdin)
tui=[c for c in clients if c["class"]=="org.vgs.tui" and c["mapped"]]
settings=[c for c in clients if c["mapped"] and c["class"]==sys.argv[1] and c.get("title")=="Plugins"]
if len(tui)!=1 or len(settings)!=1:
    print("windows"); raise SystemExit
t,s=tui[0]["at"]+tui[0]["size"],settings[0]["at"]+settings[0]["size"]
print(str(t[0]+t[2]<=s[0] or s[0]+s[2]<=t[0] or t[1]+t[3]<=s[1] or s[1]+s[3]<=t[1]).lower())' "$shell_class"
}
# The consent terminal at the output's left and the Settings window at its
# right, so a consent shot shows both. A tree from before VGS-1474 lets
# kitty's remembered maximize through as fullscreen 1, which refuses a
# move, so the terminal's fullscreen state is set to none first.
clone_arrange_consent() { # LABEL
  local tui settings x
  tui="$(clone_tui_address)"
  read -r settings x < <(clone_settings_place)
  [[ $tui == 0x* && $settings == 0x* && $x =~ ^[0-9]+$ ]] || { fail "clone-voice: the consent windows are unreadable $1"; return 1; }
  expect "the clone setup terminal leaves fullscreen $1" ok hypr dispatch "hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = \"address:$tui\" })"
  expect_poll "the clone setup terminal is not fullscreen $1" 0 clone_tui_fullscreen
  expect "the clone setup terminal is sized beside Settings $1" ok hypr dispatch "hl.dsp.window.resize({ x = 820, y = 814, relative = false, window = \"address:$tui\" })"
  expect "the clone setup terminal moves left of Settings $1" ok hypr dispatch "hl.dsp.window.move({ x = 16, y = 74, relative = false, window = \"address:$tui\" })"
  expect "the Settings window moves right of the clone setup $1" ok hypr dispatch "hl.dsp.window.move({ x = $x, y = 40, relative = false, window = \"address:$settings\" })"
  expect_poll "the consent terminal does not cover Settings $1" true clone_consent_apart
}
# clone_box tui|settings: that window's [x, y, w, h] in logical pixels,
# as hyprctl places it, its border outside.
clone_box() {
  if [[ $1 == tui ]]; then
    clone_tui_client | py_reply 'import json,sys; t=sys.stdin.read(); print(json.dumps(json.loads(t)["at"] + json.loads(t)["size"]) if t.startswith("{") else t.strip())'
  else
    window_of Plugins at size | py_reply 'import json,sys; t=sys.stdin.read(); v=json.loads(t) if t.startswith("[") else None; print(json.dumps(v[0] + v[1]) if v else t.strip())'
  fi
}
# clone_record NAME KIND [PAGE_KIND]: shot NAME's crop in items.tsv, the
# box of window KIND, and with PAGE_KIND the box of that window as
# NAME@page.
clone_record() {
  record_item "$1" "$(clone_box "$2")"
  [[ $# -lt 3 ]] || record_item "$1@page" "$(clone_box "$3")"
}
clone_anchor_shot() { # NAME TYPE TEXT
  jarvis_anchor_shot "$@"
  clone_record "$1" settings
}
clone_tui_shot() { # NAME
  park_pointer
  take_posed "$1"
  clone_record "$1" tui
}
# One line per open of the clone setup's terminal, for the window size
# readings: the terminal's hyprctl client entry, the shell windows', the
# outputs, the floating TUI rule the shell's Hyprland layer wrote to
# vgs.lua (tuiWindowLines in shell/Core/HyprlandLayer.js) and what kitty
# keeps in its cache, whose remember_window_size the scene's kitty.conf
# leaves at kitty's default.
clone_window_log() { # MODE LABEL
  local client windows monitors rule cache
  client="$(clone_tui_client)" || client=unread
  windows="$(hypr -j clients | py_reply 'import json,sys; print(json.dumps([{k: c.get(k) for k in ("class","title","at","size","floating","fullscreen","pseudo")} for c in json.load(sys.stdin) if c["mapped"] and c["class"] == sys.argv[1]]))' "$shell_class")" || windows=unread
  monitors="$(hypr -j monitors | py_reply 'import json,sys; print(json.dumps([{k: m.get(k) for k in ("name","width","height","scale","x","y","reserved","transform")} for m in json.load(sys.stdin)]))')" || monitors=unread
  rule="$(grep -F -- 'name = "vgs:tui"' "$home/.local/state/vgshell/hypr/vgs.lua" 2>/dev/null)" || rule=unread
  cache="$(find "$home/.cache/kitty" -type f -printf '%P=%s ' 2>/dev/null)" || cache=unread
  [[ -n $cache ]] || cache=none
  printf 'clone-voice-window: mode=%s open=%s client=%s shell-windows=%s monitors=%s tui-rule=%s kitty-cache=%s\n' \
    "$1" "${2// /-}" "$client" "$windows" "$monitors" "$rule" "$cache"
}
# live while the terminal's kitty runs tui/clone-voice.sh below it, waiting
# while that script runs no program for half a second, as at
# vgs_tui_cancelled's closing key (bin/lib/tui.sh), ended once the script
# has ended and present waits for its closing key.
clone_script_state() {
  local pid
  pid="$(clone_tui_client | py_reply 'import json,sys; t=sys.stdin.read(); print(json.loads(t)["pid"] if t.startswith("{") else "none")')" || return
  [[ $pid =~ ^[0-9]+$ ]] || { echo no-window; return; }
  python3 - "$pid" <<'PY'
import os, sys, time
def tree():
    children = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        try:
            with open(f"/proc/{entry}/stat") as stat:
                parent = int(stat.read().rsplit(")", 1)[1].split()[1])
            with open(f"/proc/{entry}/cmdline", "rb") as cmdline:
                words = cmdline.read().split(b"\0")
        except OSError:
            continue
        children.setdefault(parent, []).append((int(entry), words))
    return children
def scripts(children):
    pending, found = [int(sys.argv[1])], []
    while pending:
        for pid, words in children.get(pending.pop(), []):
            clean = [word for word in words if word]
            head = os.path.basename(clean[0]) if clean else b""
            if head in (b"bash", b"sh") and len(clean) > 1 and clean[1].endswith(b"tui/clone-voice.sh"):
                found.append(pid)
            pending.append(pid)
    return found
children = tree()
live = scripts(children)
if not live:
    print("ended")
    raise SystemExit
if any(children.get(pid) for pid in live):
    print("live")
    raise SystemExit
time.sleep(0.5)
children = tree()
print("waiting" if scripts(children) == live and not any(children.get(pid) for pid in live) else "live")
PY
}
clone_curl_held() { [[ -e $clone_world/curl-held ]] && echo held || echo waiting; }
clone_record_held() { [[ -e $clone_world/record-held ]] && echo held || echo waiting; }
clone_world_marker() { [[ -f $clone_world/state/vgshell/jarvis/clone-ready.json ]] && echo ready || echo absent; }
# Whether the tree's clone setup waits for a key after No (VGS-1475).
clone_holds_cancel() { grep -qF -- 'vgs_tui_cancelled' "$repo/shell/plugins/vgs.jarvis/tui/clone-voice.sh"; }
clone_refuses_before_consent() { grep -qF -- 'clone check' "$repo/shell/plugins/vgs.jarvis/tui/clone-voice.sh"; }
active_class() { active_window | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v[0]) if v else "none")'; }
clone_prepare_world() { # MODE
  clone_world="$sandbox/clone-world-$1"
  if [[ ! -d $clone_world ]]; then
    if ! python3 "$clone_world_tool" prepare "$clone_world" "$repo/shell/plugins/vgs.jarvis"; then
      fail "clone-voice: the clone setup's world of doubles is not prepared"
      return 1
    fi
  fi
  if [[ -f $home/.local/state/vgshell/theme/gum.env ]]; then
    mkdir -p -- "$clone_world/state/vgshell/theme" &&
      cp -- "$home/.local/state/vgshell/theme"/gum.* "$clone_world/state/vgshell/theme/" ||
      fail "clone-voice: gum's theme is not copied to the world"
  fi
}
# clone_key LABEL WTYPE_ARGS...: keys typed into the floating terminal once
# it holds the keyboard.
clone_key() {
  local label="$1" address
  shift
  address="$(clone_tui_address)"
  [[ $address == 0x* ]] || { fail "clone-voice: no terminal to type $label into"; return 1; }
  expect "the terminal is focused for $label" ok hypr dispatch "hl.dsp.focus({ window = \"address:$address\" })"
  expect_poll "the terminal holds the keyboard for $label" '"org.vgs.tui"' active_class
  type_keys "$@" || { fail "clone-voice: typing $label failed"; return 1; }
}
# The Jarvis page shown again on Details, its daemon still running.
clone_page_show() { # LABEL
  expect "the Settings window opens $1" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps $1" 1 settings_count
  expect "the window opens the Jarvis page $1" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown $1" '"vgs.jarvis"' settings_page
  page_details
}
clone_settings_tab() { # LABEL
  settings_tab_click Settings || fail "the click on the Settings tab failed $1"
  expect_poll "the Jarvis page shows Settings $1" 0 settings_tab
}
# The clone setup's requirements the shell does not find, stood in by
# programs no run reaches: the consent shots stop at gum's first question,
# and the step runs find the world's doubles first on their PATH.
clone_tui_standins=()
clone_tui_requirements() {
  local commands command
  clone_tui_standins=()
  commands="$(python3 -c 'import json,sys; print("\n".join(json.load(open(sys.argv[1]))["tui"]["clone-voice"]["requires"]))' "$repo/shell/plugins/vgs.jarvis/manifest.json")" || return 1
  while IFS= read -r command; do
    [[ $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || return 1
    clone_tui_standins+=("$command")
  done <<<"$commands"
}
# The real clone setup in a kitty themed as the shell, gum's confirm
# marking each question, as dictation-setup does for Voice's setup. While
# $sandbox/clone-voice-steps names a world (clone-world.py prepare), a run
# is a step run: the terminal stand-in hands present a copy of the
# snapshot whose artifacts.json points at that world's synthetic downloads
# and runs it with the world's doubles first on PATH and its state and data
# roots, so the script's own setup-local runs every step and reaches no
# network, model, microphone or the daemon's roots.
clone_terminal_on() { # KITTY GUM MODE
  local bg fg theme_name
  # Only gum is applied: terminal reload targets can signal host terminals.
  cp -RT -- "$fixture_targets/gum" "$repo/themes/targets/gum" || { fail "clone-voice: gum's theme target is not copied"; return 1; }
  set_mode "$3" || return 1
  theme_name="$(ipc smoke themeName)" || { fail "clone-voice: the theme is unreadable"; return 1; }
  if [[ $theme_name != vgs ]]; then
    mkdir -p -- "$home/.config/vgshell/themes/$theme_name"
    cp -- "$theme_file" "$home/.config/vgshell/themes/$theme_name/theme.json"
  fi
  sandbox_vgshell theme apply "$theme_name" >/dev/null || { fail "clone-voice: gum's theme did not apply"; return 1; }
  bg="$(ipc smoke themeValue color.background)" fg="$(ipc smoke themeValue color.text)"
  python3 - "$bg" "$fg" "$sandbox/clone-voice-kitty.conf" <<'PY' || { fail "clone-voice: terminal colours are unreadable"; return 1; }
import json,sys
background,foreground=("#"+json.loads(v)[-6:] for v in sys.argv[1:3])
with open(sys.argv[3],"w") as out:
    out.write(f"background {background}\nforeground {foreground}\nconfirm_os_window_close 0\nshell_integration disabled\nenable_audio_bell no\n")
PY
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'marker=%q confirms=%q gum=%q\n' "$sandbox/clone-voice-confirm" "$sandbox/clone-voice-confirms" "$2"
    printf '[[ ${1:-} != confirm ]] || { : >"$marker"; read -r question <<<"${*: -1}"; printf "%%s\\n" "$question" >>"$confirms"; }\nexec "$gum" "$@"\n'
  } >"$shim/gum" && chmod 755 "$shim/gum" || { fail "clone-voice: the gum wrapper is not written"; return 1; }
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'display_client=%q\n' "$sandbox/display-client"
    printf 'kitty=%q config=%q presenter=%q key=%q script=%q steps=%q tool=%q\n' "$1" "$sandbox/clone-voice-kitty.conf" "$tui_self" vgs.jarvis/clone-voice \
      "$repo/shell/plugins/vgs.jarvis/tui/clone-voice.sh" "$sandbox/clone-voice-steps" "$clone_world_tool"
    cat <<'EOF'
app_id="" title=""
while [[ $# -gt 0 && $1 != -- ]]; do
  case "$1" in --app-id=*) app_id="${1#*=}" ;; --title=*) title="${1#*=}" ;; *) exit 70 ;; esac
  shift
done
[[ $# -gt 0 ]] || exit 70
shift
[[ ${1:-} == "$presenter" && ${2:-} == present ]] || exit 70
run=("$@") plugin="" dir="" record=""
shift 2
while [[ $# -ge 2 && $1 != -- ]]; do
  case "$1" in --plugin) plugin="$2" ;; --dir) dir="$2" ;; --record) record="$2" ;; esac
  shift 2
done
[[ ${1:-} == -- && $record == "$key" ]] || exit 70
shift
# Only the clone setup's own script runs, from the core's private copy.
[[ $# -eq 1 && $1 == tui/clone-voice.sh && $plugin == vgs.jarvis && $dir == /* && -f $dir/tui/clone-voice.sh && ! -L $dir/tui/clone-voice.sh ]] || exit 70
cmp -s -- "$script" "$dir/tui/clone-voice.sh" || exit 70
if [[ -f $steps ]]; then
  world="$(<"$steps")"
  copy="$world/snapshot-$$"
  python3 "$tool" snapshot "$world" "$dir" "$copy" || exit 70
  for i in "${!run[@]}"; do
    [[ ${run[i]} == -- ]] && break
    [[ ${run[i]} != --dir ]] || run[i + 1]="$copy"
  done
  # The installer doubles read their world from UV_CACHE_DIR's parent.
  export PATH="$world/hold:$world/bin:$PATH" XDG_STATE_HOME="$world/state" XDG_DATA_HOME="$world/data" \
    UV_CACHE_DIR="$world/data/vgshell/jarvis/local/cache"
fi
# kitty's documented --class retains the core's floating size class.
# https://sw.kovidgoyal.net/kitty/invocation/
exec "$display_client" "$kitty" --config "$config" --class "$app_id" --title "$title" "${run[@]}"
EOF
  } >"$tui_terminal" && chmod 755 "$tui_terminal" || { fail "clone-voice: the kitty terminal is not written"; return 1; }
}
# The clone setup's terminal asking its first consent question, floating.
clone_consent_shown() { # LABEL
  expect_poll "the clone setup asks its first consent question $1" asking clone_asking
  expect_poll "the clone setup's floating terminal maps $1" 1 clone_tui_windows
  expect "the clone setup's terminal floats $1" true clone_tui_floating
}
# The clone setup's terminal closed by the compositor.
clone_tui_close() { # LABEL
  local address
  address="$(clone_tui_address)"
  [[ $address == 0x* ]] || { fail "clone-voice: the floating terminal is unreadable $1"; return; }
  expect "the clone setup's terminal closes $1" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  expect_poll "the core sees the closed clone setup run $1" idle key_idle vgs.jarvis/clone-voice
  expect_poll "no floating terminal is left $1" 0 clone_tui_windows
}
# A step run of the clone setup, opened as the step's button opens it.
clone_step_open() { # MODE LABEL
  rm -f -- "${sandbox:?}/clone-voice-confirm" "${sandbox:?}/clone-voice-confirms"
  shots_baseline_safety expect "the clone setup opens $2" ok settings_act vgs.jarvis clonedVoiceSetup
  clone_consent_shown "$2"
  clone_window_log "$1" "$2"
}
clone_failure_open() { # MODE LABEL
  rm -f -- "${sandbox:?}/clone-voice-confirm" "${sandbox:?}/clone-voice-confirms"
  shots_baseline_safety expect "the clone setup opens $2" ok settings_act vgs.jarvis clonedVoiceSetup
  expect_poll "the clone setup's floating terminal maps $2" 1 clone_tui_windows
  expect "the clone setup's terminal floats $2" true clone_tui_floating
  clone_window_log "$1" "$2"
}
# The clone setup's terminal at each step after the first question, over
# the world clone-world.py prepares for MODE: No at the first question;
# Yes twice without the Large tier, setup-local's refusal; then Yes to
# each question with the model download held at its first file, the
# recording question, and the end once setup-local published its marker.
clone_steps() { # MODE
  local mode="$1" marker precheck
  clone_prepare_world "$mode" || return
  marker="$clone_world/state/vgshell/jarvis/local-ready.json"
  precheck=false
  clone_refuses_before_consent && precheck=true
  printf '%s\n' "$clone_world" >"$sandbox/clone-voice-steps"
  clone_step_open "$mode" "for the No answer"
  clone_key "No" n
  if clone_holds_cancel; then
    expect_poll "the clone setup waits for its closing key after No" waiting clone_script_state
    clone_tui_shot "clone-voice-$mode-tui-declined"
    clone_key "the closing key after No" -k Return
    expect_poll "the core sees the closed clone setup run after No" idle key_idle vgs.jarvis/clone-voice
    expect_poll "no floating terminal is left after No" 0 clone_tui_windows
  else
    expect_poll "the clone setup ends after No" ended clone_script_state
    if [[ $(clone_tui_windows) == 1 ]]; then
      clone_tui_shot "clone-voice-$mode-tui-declined"
      clone_tui_close "after No"
    else
      printf 'clone-voice: declined-window=closed mode=%s\n' "$mode"
      park_pointer
      take_posed "clone-voice-$mode-tui-declined"
      expect_poll "no floating terminal is left after No" 0 clone_tui_windows
    fi
  fi
  mv -T -- "$marker" "$marker.aside" || fail "clone-voice: the world's Large tier marker is not set aside"
  if "$precheck"; then
    clone_failure_open "$mode" "without the Large tier"
    expect_poll "the clone setup asks no consent without the Large tier" 0 clone_confirms
  else
    clone_step_open "$mode" "without the Large tier"
    clone_key "Yes to the use text without the Large tier" -k Return
    expect_poll "the clone setup asks whose voice it is without the Large tier" 2 clone_confirms
    clone_key "Yes to whose voice without the Large tier" -k Return
  fi
  expect_poll "the clone setup ends without the Large tier" ended clone_script_state
  clone_tui_shot "clone-voice-$mode-tui-failed"
  clone_tui_close "without the Large tier"
  mv -T -- "$marker.aside" "$marker" || fail "clone-voice: the world's Large tier marker is not put back"
  clone_step_open "$mode" "for its steps"
  clone_key "Yes to the use text" -k Return
  expect_poll "the clone setup asks whose voice it is" 2 clone_confirms
  clone_tui_shot "clone-voice-$mode-tui-permission"
  : >"$clone_world/hold-curl"
  clone_key "Yes to whose voice" -k Return
  expect_poll "the clone setup's model download is held" held clone_curl_held
  clone_tui_shot "clone-voice-$mode-tui-busy"
  rm -f -- "${clone_world:?}/hold-curl"
  expect_poll "the clone setup asks to start recording" 3 clone_confirms
  clone_tui_shot "clone-voice-$mode-tui-recording-ready"
  : >"$clone_world/hold-record"
  clone_key "Start recording" -k Return
  expect_poll "the clone setup's recording is held" held clone_record_held
  clone_tui_shot "clone-voice-$mode-tui-recording"
  rm -f -- "${clone_world:?}/hold-record"
  expect_poll "the clone setup ends after its recording" ended clone_script_state
  expect_poll "setup-local published the clone marker in the world" ready clone_world_marker
  clone_tui_shot "clone-voice-$mode-tui-finished"
  clone_tui_close "after the finished setup"
  rm -f -- "${sandbox:?}/clone-voice-steps"
}
# Whether box A, [x, y, w, h], holds box B.
clone_box_holds() { python3 -c 'import json,sys; a,b=(json.loads(v) for v in sys.argv[1:3]); print(str(a[0]<=b[0] and a[1]<=b[1] and a[0]+a[2]>=b[0]+b[2] and a[1]+a[3]>=b[1]+b[3]).lower())' "$1" "$2"; }
scene_clone-voice() { # MODE
  local mode="$1" state="$home/.local/state/vgshell/jarvis" data="$home/.local/share/vgshell/jarvis" world="$sandbox/jarvis-world"
  local auto setup_label remove_label kitty_bin gum_bin command covered
  jarvis_setup_requirements || fail "the Jarvis requirement stand-ins are not written"
  mkdir -p -- "$state" "$data/local/venv/bin"
  cp -- "$checkout/scripts/fixtures/jarvis-local-speech/standin.py" "$data/local/venv/bin/python"
  chmod 700 -- "$data/local/venv/bin/python"
  python3 -c 'import json,os,sys
assert "large" in json.load(open(sys.argv[1]))["tiers"]
open(sys.argv[3],"w").write(json.dumps({"tier": "large", "data": os.path.realpath(sys.argv[2])}))
open(os.path.join(sys.argv[2],"scenario.json"),"w").write(json.dumps({"start": "ready"}))' "$repo/shell/plugins/vgs.jarvis/artifacts.json" "$data/local" "$state/local-ready.json" ||
    fail "the Large local voice marker is not written"
  cp -- "$world/local-mode" "$sandbox/clone-voice-local-mode" 2>/dev/null || printf 'absent\n' >"$sandbox/clone-voice-local-mode"
  cp -- "$world/local-tiers.json" "$sandbox/clone-voice-local-tiers" || fail "the planted local tiers are not saved"
  printf 'ready\n' >"$world/local-mode"
  auto="$(clone_large_tiers "$world/local-tiers.json")" || fail "setup-local's Large choices are not read"
  if clone_ships; then
    cp -- "$world/clone-status.json" "$sandbox/clone-voice-status" || fail "the planted clone status is not saved"
    clone_answer info "Not set up" setup false || fail "the clone status answer is not written"
    # The manager opens the clone setup only while the scan finds its
    # requirements, so its runs reach the terminal and raise no notice.
    clone_tui_requirements || fail "the clone setup's requirement stand-ins are not written"
  fi
  tree_rescan "the clone voice stand-ins are scanned"
  ! clone_ships || capture_terminal_ready
  ! clone_ships || clone_setting false
  jarvis_voice_page "beside a ready Large local voice"
  if ! clone_ships; then
    # A tree from before the Cloned voice: its Local voice model's section
    # and Setup tab at the same places.
    clone_settings_tab "before the Cloned voice"
    expect_poll "the Local voice field reads the Large pick" false jarvis_select_list_open "$auto"
    clone_settings_shot "clone-voice-$mode-before-settings"
    page_setup
    expect_poll "the Jarvis Setup tab draws its steps before the Cloned voice" True jarvis_setup_drawn
    clone_anchor_shot "clone-voice-$mode-before-setup" Field "$(jarvis_input_label)"
  else
    { read -r setup_label && read -r remove_label; } < <(python3 -c 'import json,sys
row=json.load(open(sys.argv[1]))["status"]["clonedVoiceSetup"]
print(row["actions"]["setup"]["label"]); print(row["actions"]["remove"]["label"])' "$repo/shell/plugins/vgs.jarvis/manifest.json") ||
      fail "the manifest names no Cloned voice step, Set up or Remove action"
    clone_tab="$(status_tab vgs.jarvis clonedVoiceSetup)" && [[ $clone_tab == Details || $clone_tab == Setup ]] ||
      fail "the Cloned voice row's tab is unreadable: $clone_tab"
    # off: no recording, the setting off.
    clone_page
    expect_poll "the Cloned voice step reads Not set up" "Not set up" clone_step clonedVoiceSetup
    expect_poll "the Cloned voice step offers $setup_label" shown clone_offers "$setup_label"
    clone_row_shot "$mode" off
    clone_settings_tab "with the Cloned voice off"
    expect_poll "the daemon holds the Cloned voice off" false clone_daemon_setting
    expect_poll "the Local voice field reads the Large pick" false jarvis_select_list_open "$auto"
    clone_settings_shot "clone-voice-$mode-off-settings"
    # consent: the real clone setup at its first question, over the
    # Settings tab, then opened by the row's button on its tab,
    # each moved beside the Settings window (clone_arrange_consent),
    # then alone once the Settings window closes; then its later steps.
    if kitty_bin="$(command -v kitty)" && gum_bin="$(command -v gum)"; then
      if clone_terminal_on "$kitty_bin" "$gum_bin" "$mode"; then
        clone_prepare_world "$mode" || return
        printf '%s\n' "$clone_world" >"$sandbox/clone-voice-steps"
        rm -f -- "${sandbox:?}/clone-voice-confirm" "${sandbox:?}/clone-voice-confirms"
        shots_baseline_safety expect "the clone setup opens over the Settings tab" ok settings_act vgs.jarvis clonedVoiceSetup
        clone_consent_shown "over the Settings tab"
        clone_arrange_consent "over the Settings tab"
        if [[ $(clone_asking) == asking && $(clone_tui_windows) == 1 ]]; then
          clone_window_log "$mode" "settings-tab"
          park_pointer
          take_posed "clone-voice-$mode-consent-settings"
          clone_record "clone-voice-$mode-consent-settings" tui settings
          clone_tui_close "over the Settings tab"
        fi
        clone_page
        rm -f -- "${sandbox:?}/clone-voice-confirm" "${sandbox:?}/clone-voice-confirms"
        settings_press --type RowAction "$setup_label" || fail "the click on $setup_label failed"
        clone_consent_shown "from $clone_tab"
        clone_arrange_consent "from $clone_tab"
        if [[ $(clone_asking) == asking && $(clone_tui_windows) == 1 ]]; then
          clone_window_log "$mode" "${clone_tab,,}-tab-button"
          park_pointer
          take_posed "clone-voice-$mode-consent-${clone_tab,,}"
          clone_record "clone-voice-$mode-consent-${clone_tab,,}" tui settings
          # A terminal that holds the whole Settings window draws the same
          # frame once that window closes, which shot.sh refuses as stale;
          # the sheet then crops the terminal from that consent shot.
          covered="$(clone_box_holds "$(clone_box tui)" "$(clone_box settings)")"
          settings_close
          if [[ $covered == true ]]; then
            printf 'clone-voice: consent-tui=covered mode=%s crop=clone-voice-%s-consent-%s\n' "$mode" "$mode" "${clone_tab,,}"
          else
            clone_tui_shot "clone-voice-$mode-consent-tui"
          fi
          clone_tui_close "alone"
        fi
        clone_page_show "for the clone setup's steps"
        clone_steps "$mode"
      fi
      rm -f -- "${shim:?}/gum" "${sandbox:?}/clone-voice-steps"
    else
      fail "clone-voice: kitty or gum is missing, so the consent question is not drawn"
    fi
    terminal_stand_in
    [[ $(settings_count) == 1 ]] || clone_page_show "for the cloned state"
    clone_page
    # cloned: a clone setup run ended with the recording and its marker
    # present, then the setting turned on.
    hold_runs
    forget_record
    shots_baseline_safety expect "a clone setup run opens over the stand-in terminal" ok settings_act vgs.jarvis clonedVoiceSetup
    expect_poll "the stand-in clone setup run is live" busy key_idle vgs.jarvis/clone-voice
    printf 'RIFF' >"$state/voice-reference.wav" && chmod 600 -- "$state/voice-reference.wav" && printf '{}\n' >"$state/clone-ready.json" ||
      fail "the planted recording and clone marker are not written"
    clone_answer ok Ready remove true || fail "the clone status answer is not written"
    release_runs
    expect_run_end "the stand-in clone setup run ends" vgs.jarvis/clone-voice
    expect_poll "no stand-in terminal window is left after the clone setup" 0 clone_tui_windows
    clone_setting true
    expect_poll "the daemon holds the Cloned voice on" true clone_daemon_setting
    expect_poll "the Cloned voice step reads Ready" Ready clone_step clonedVoiceSetup
    expect_poll "the Cloned voice step offers $remove_label" shown clone_offers "$remove_label"
    clone_row_shot "$mode" cloned
    clone_settings_tab "with the Cloned voice on"
    clone_settings_shot "clone-voice-$mode-cloned-settings"
    # removed: Remove recording's run ended; the page reports whether the
    # runtime turned the setting off.
    clone_page
    hold_runs
    forget_record
    settings_press --type RowAction "$remove_label" || fail "the click on $remove_label failed"
    expect_poll "the stand-in recording removal run is live" busy key_idle vgs.jarvis/clone-voice-remove
    rm -f -- "${state:?}/voice-reference.wav" "${state:?}/clone-ready.json"
    clone_answer info "Not set up" setup false || fail "the clone status answer is not written"
    release_runs
    expect_run_end "the stand-in recording removal run ends" vgs.jarvis/clone-voice-remove
    expect_poll "no stand-in terminal window is left after the removal" 0 clone_tui_windows
    expect_poll "the Cloned voice step reads Not set up after the removal" "Not set up" clone_step clonedVoiceSetup
    expect_poll "the Cloned voice step offers $setup_label again" shown clone_offers "$setup_label"
    clone_row_shot "$mode" removed
    clone_settings_tab "after the removal"
    printf 'clone-voice: removed-setting mode=%s value=%s\n' "$mode" "$(clone_daemon_setting)"
    clone_settings_shot "clone-voice-$mode-removed-settings"
    # large-not-ready: Large chosen, by Auto here, and not set up yet, as on
    # home when the owner reported it (VGS-2735): the clone probe reads the
    # tier not ready. The row is the tree's own SetupGate's, planted
    # through the held provider: an older tree reads only the probe and
    # asks for the Large model, a later one says Large is not ready and
    # offers Set up local voice.
    expect "the Jarvis status provider is held for the Large model not ready" held ipc smoke holdStatus service vgs.jarvis
    local large_row
    large_row="$("$node_bin" - "$repo" <<'JSCLONELARGE'
const path = require("node:path");
const tree = process.argv[2];
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const answer = { tone: "info", text: "Not set up", action: "setup", recording: false, tierReady: false };
console.log(JSON.stringify(gate.clonedVoiceStep(answer, "local", "large", null)));
JSCLONELARGE
)" || fail "the Large model not ready row is unreadable"
    expect "the Large model not ready row publishes" ok ipc smoke heldStatusSet clonedVoiceSetup "$large_row"
    page_setup
    jarvis_label_shot "clone-voice-$mode-large-not-ready" "$(jarvis_status_label clonedVoiceSetup)" 96
  fi
  park_pointer
  settings_close
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  rm -f -- "${state:?}/local-ready.json" "${data:?}/local/scenario.json"
  cp -- "$sandbox/clone-voice-local-mode" "$world/local-mode"
  cp -- "$sandbox/clone-voice-local-tiers" "$world/local-tiers.json" || fail "the planted local tiers are not put back"
  if clone_ships; then cp -- "$sandbox/clone-voice-status" "$world/clone-status.json" || fail "the planted clone status is not put back"; fi
  for command in "${clone_tui_standins[@]}"; do rm -f -- "${shim:?}/$command"; done
  clone_tui_standins=()
  jarvis_restore_requirements
}

# jarvis_home_setting CONFIG VALUE: the Jarvis home folder setting in the
# user's shell.json, "" for none, delivered by a reload.
jarvis_home_setting() {
  python3 - "$1" "$2" <<'PY' || fail "the Jarvis home folder setting is not written"
import json,os,sys
value=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else {"version": 2}
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
if sys.argv[2]: row["home"]=sys.argv[2]
else: row.pop("home",None)
open(sys.argv[1],"w").write(json.dumps(value))
PY
  expect "the Jarvis home folder setting is delivered" ok ipc shell reloadConfig
}
# The daemon's J09 world gives it a HOME of its own, so a folder the scene
# makes under the sandbox HOME is not the daemon's. jarvis_home_lease_on
# runs the daemon with the sandbox HOME until jarvis_home_lease_off puts the world's lease back. The world
# still owns every child and stand-in.
jarvis_home_lease_on() {
  local lease="$sandbox/jarvis-world/lease.sh"
  cp -- "$lease" "$sandbox/jarvis-home-lease-before" || return 1
  python3 - "$lease" "$home" <<'PYLEASE'
from pathlib import Path
import shlex,sys
Path(sys.argv[1]).write_text('\n'.join(['#!/bin/bash','set -euo pipefail','exec 3<&0',
    'exec bash "$1" "$2" -- bash -c \'export HOME="$1"; shift; exec node "$@" <&3 3<&-\' jarvis-home '+shlex.quote(sys.argv[2])+' "$3" --tree "$4"','']))
PYLEASE
}
jarvis_home_lease_off() {
  cp -- "$sandbox/jarvis-home-lease-before" "$sandbox/jarvis-world/lease.sh"
}
# The Setup section with an empty home folder chosen, which holds no
# kendex mail tool, where the tree offers its Agent fleet row, then the
# Jarvis session row and the console's main Jarvis line for that folder.
# A tree from before D126 lays its own package out in the folder; a later
# tree reads it as no Jarvis home yet. Where the tree's Home folder step
# offers the main computer's home, that step is planted as it reads while
# Main Jarvis host names another computer, so no read leaves the sandbox.
scene_jarvis-fleet() { # MODE
  local config="$home/.config/vgshell/shell.json" folder="$home/jarvis-home" rows key value
  rm -rf -- "${folder:?}"
  mkdir -p -- "$folder"
  jarvis_home_lease_on || fail "the Jarvis daemon's sandbox HOME lease is not written"
  jarvis_home_setting "$config" "~/jarvis-home"
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
  expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
  page_setup
  expect_poll "the Jarvis Setup section draws its rows" True jarvis_setup_drawn
  expect_poll "the Jarvis session row reads the folder" reported jarvis_session_reported
  # The Home folder step reads Done in a tree that lays its package out,
  # and Done sorts after the open steps, so the shot anchors on that step.
  jarvis_label_shot "jarvis-fleet-$1" "$(jarvis_status_label setupHome)" 96
  jarvis_label_shot "jarvis-fleet-$1-session" "$(jarvis_status_label sessionStart)" 96
  expect "the Jarvis status provider is held for the main computer's home" held ipc smoke holdStatus service vgs.jarvis
  rows="$("$node_bin" - "$repo" "$folder" <<'JSCLONE'
const path = require("node:path");
const [tree, folder] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
// A tree without the step's clone route has no such state to plant.
if (typeof gate.homeSetupStep === "function")
    // A tree with the Jarvis package row names the main computer
    // (SetupGate.copyOf); an older one takes whether there is one.
    console.log("setupHome\t" + JSON.stringify(gate.readiness({ kind: "answered", causes: ["home=not-set-up"] }, { kind: "ready", path: folder }, undefined,
        typeof gate.copyOf === "function" ? "jarvis-main" : true).setupHome));
JSCLONE
)" || fail "the main computer's Home folder step is unreadable"
  while IFS=$'\t' read -r key value; do
    [[ -n $key ]] || continue
    expect "the main computer's Home folder step publishes" ok ipc smoke heldStatusSet "$key" "$value"
  done <<<"$rows"
  jarvis_label_shot "jarvis-fleet-$1-main" "$(jarvis_status_label setupHome)" 96
  settings_close
  expect "the Jarvis console opens on the folder" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps on the folder" 1 window_count Jarvis
  expect_poll "the console reads the main Jarvis route for the folder" unavailable jarvis_reach_kind
  park_pointer
  take_posed "jarvis-fleet-$1-console"
  expect "the Jarvis console hides" ok ipc shell hide window vgs.jarvis
  expect_poll "the Jarvis console is gone" 0 window_count Jarvis
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  jarvis_home_setting "$config" ""
  jarvis_home_lease_off
  rm -rf -- "${folder:?}"
}
# One scratch Jarvis home. Reuse the package doubles for role and session
# reads. The before tree hands its former Main Jarvis host setting back to
# the same double, and nobody can start a real session or reach a host.
jarvis_role_fixture() { # FOLDER MAIN CHECKED_AT
  local folder="$1" package="$1/.agents/skills/jarvis/scripts"
  "$node_bin" -e 'require(process.argv[1]).jarvisHome(process.argv[2], process.argv[3])' \
    "$repo/scripts/fixtures/jarvis/home.js" "$folder" "$repo" || return 1
  install -m 755 -- "$repo/scripts/fixtures/jarvis/satellite-package.py" "$package/satellite-fixture" || return 1
  install -m 755 -- "$repo/scripts/fixtures/jarvis/session-package.py" "$package/session-fixture" || return 1
  cat >"$package/jarvis-session" <<'ROLESESSION' || return 1
#!/usr/bin/env bash
case "${1:-}:${2:-}" in
  main-host:*|status:--main|forward:*|forward-wait:*) exec "${BASH_SOURCE[0]%/*}/satellite-fixture" "$@" ;;
  *) exec "${BASH_SOURCE[0]%/*}/session-fixture" "$@" ;;
esac
ROLESESSION
  chmod 755 -- "$package/jarvis-session" || return 1
  python3 - "$package" "$2" "$3" <<'PYROLE'
import json, sys
from pathlib import Path

package, main, checked = Path(sys.argv[1]), sys.argv[2], sys.argv[3]
(package / "satellite.json").write_text(json.dumps(dict(main=main, reachable=True, checked_at=checked)))
state, reason = ("stopped", "never-started") if main else ("running", "existing")
answers = {
    "status": {"object": {"state": state, "reason": reason}},
    "stop": {"object": {"state": "stopping", "reason": "stop-requested"}},
}
(package / "answers.json").write_text(json.dumps(answers))
PYROLE
}

jarvis_role_setting() { # CONFIG HOME_NAME MAIN LEGACY
  user_config_write python3 - "$@" <<'PYROLESETTING'
import json, sys
from pathlib import Path

config, home, main, legacy = sys.argv[1:]
settings = json.loads(Path(config).read_text())
rows = settings.setdefault("plugins", [])
row = next((row for row in rows if row["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}
    rows.append(row)
row.update(home="~/" + home, startAtBoot=False)
if legacy == "true":
    row["mainHost"] = main
print(json.dumps(settings))
PYROLESETTING
}

jarvis_role_setup_rows() {
  ipc smoke setupRows "$settings_kind" vgs.settings | py_reply 'import json, sys
text = sys.stdin.read()
if not text.startswith("["):
    print(text.strip())
    raise SystemExit
rows = {row["key"]: row for row in json.loads(text)}
session = rows.get("sessionStart")
stop = session is not None and any(button["enabled"] and button["tui"] == "stop-session" for button in session["buttons"])
print(" ".join(name for name, present in (("role", "jarvisMain" in rows), ("session", session is not None), ("stop", stop)) if present))'
}

jarvis_role_help_shown() { # LABEL
  ipc smoke helpParagraphGeometry "$settings_kind" vgs.settings "$1" vgs.jarvis |
    py_reply 'import sys; text=sys.stdin.read().strip(); print("shown" if text.startswith("[") else text)'
}

# The shipped presenter asks in real gum. A refusal in the terminal's own
# PATH keeps an accidental confirmation from reaching any vgshell IPC.
jarvis_role_stop_shot() { # WORLD NAME
  local world="$1"
  terminal_world_style "$world" || return 1
  terminal_world_gum "$world" confirm || return 1
  cat >"$world/bin/vgshell" <<'ROLEDENY' || return 1
#!/usr/bin/env bash
: >"${TERMINAL_SHOT_READY:?}.stop-attempted"
exit 71
ROLEDENY
  chmod 755 -- "$world/bin/vgshell" || return 1
  terminal_shot "$world" "$2" org.vgs.tui 'Stop Jarvis' \
    "$repo/bin/vgshell-tui" present --plugin vgs.jarvis --dir "$repo/shell/plugins/vgs.jarvis" -- \
    tui/stop-session.sh || return 1
  [[ ! -e $world/drawn.stop-attempted ]] || { fail "the Stop terminal tried to send IPC"; return 1; }
}

# shellcheck disable=SC2031 # The assertion functions update the caller's failure count.
scene_jarvis-role() { # MODE
  local mode="$1" world="$sandbox/jarvis-role-$1" config="$home/.config/vgshell/shell.json"
  local role folder main legacy=true stop=false key label entry clock checked_at=2026-11-26T14:20:00Z
  local before="$failures" want
  tree_has shell/plugins/vgs.jarvis/manifest.json '"jarvisMain":' && legacy=false
  [[ ! -x $repo/shell/plugins/vgs.jarvis/tui/stop-session.sh ]] || stop=true
  mkdir -p -- "$world"
  cp -- "$config" "$world/shell.json"
  shots_baseline_safety expect "Jarvis is off before planting the role fixture" False plugin_enabled vgs.jarvis
  [[ $failures == "$before" ]] || return 1
  jarvis_home_lease_on || { fail "the Jarvis sandbox home lease is not prepared"; return 1; }
  jarvis_setup_requirements || { fail "the Jarvis requirement stand-ins are not prepared"; return 1; }
  tree_rescan "the Jarvis role scene's requirements are scanned"
  for role in main satellite; do
    main=""
    [[ $role != satellite ]] || main=jarvis-main:/home/fixture/Jarvis
    folder="$home/jarvis-role-$mode-$role"
    jarvis_role_fixture "$folder" "$main" "$checked_at" || { fail "the Jarvis $role home fixture is not prepared"; return 1; }
    jarvis_role_setting "$config" "${folder##*/}" "$main" "$legacy" || { fail "the Jarvis $role home setting is not written"; return 1; }
    shots_baseline_safety expect "the Jarvis $role home setting is delivered" ok ipc shell reloadConfig
    shots_baseline_safety expect "Jarvis enables as $role" ok ipc shell setPluginEnabled vgs.jarvis true
    shots_baseline_safety expect_poll "the Jarvis $role daemon answers" ready jarvis_started
    shots_baseline_safety expect_poll "the Jarvis package reports $role" "$role" jarvis_reach_kind
    close_notices
    shots_baseline_safety expect "Settings opens for Jarvis $role" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.jarvis"}'
    shots_baseline_safety expect_poll "Settings maps for Jarvis $role" 1 settings_count
    shots_baseline_safety expect_poll "Settings shows Jarvis $role" '"vgs.jarvis"' settings_page
    page_setup

    key=sessionStart
    want=session
    if "$legacy"; then
      label=Running
      [[ $role != satellite ]] || label="Not started"
      shots_baseline_safety expect_poll "the old $role session row reports its session" "$label" jarvis_status_text sessionStart
    else
      key=jarvisMain
      label="This computer"
      want="role session"
      if [[ $role == satellite ]]; then
        want=role
        clock="$(env -u TZ date -d "$checked_at" +%H:%M)" || return 1
        label="jarvis-main: reachable · checked $clock"
      elif "$stop"; then
        want="role session stop"
        shots_baseline_safety expect_poll "Jarvis main shows its running session" Running jarvis_status_text sessionStart
      fi
      shots_baseline_safety expect_poll "the role row shows its $role reading" "$label" jarvis_status_text jarvisMain
    fi
    shots_baseline_safety expect_poll "Setup shows the $role role and session controls for this revision" "$want" jarvis_role_setup_rows
    [[ $failures == "$before" ]] || return 1
    label="$(jarvis_status_label "$key")" || return 1
    jarvis_label_shot "jarvis-role-$mode-$role-setup" "$label" 96

    if [[ $role == main ]] && "$stop"; then
      jarvis_role_stop_shot "$world/terminal" "jarvis-role-$mode-main-stop" ||
        { fail "the Stop Jarvis confirmation could not be captured"; return 1; }
      shots_baseline_safety expect "the Stop question leaves the fixture session running" Running jarvis_status_text sessionStart
    fi

    settings_tab_click Settings || { fail "the click on the Jarvis Settings tab failed"; return 1; }
    shots_baseline_safety expect_poll "the Jarvis Settings tab is shown" Settings settings_tab_text
    jarvis_anchor_shot "jarvis-role-$mode-$role-home" SectionHeader Home
    if [[ $role == main ]]; then
      entry="$(info_entry vgs.jarvis brain)" || return 1
      IFS=$'\t' read -r _ label _ <<<"$entry"
      settings_press --type SemanticLabel "$label" SettingField "$label" ||
        { fail "the click on Jarvis's $label help failed"; return 1; }
      shots_baseline_safety expect_poll "Jarvis's $label help draws" shown jarvis_role_help_shown "$label"
      [[ $failures == "$before" ]] || return 1
      park_pointer
      take "jarvis-role-$mode-account"
      info_close_click "$label" || { fail "Jarvis's $label help Close failed"; return 1; }
      shots_baseline_safety expect_poll "Jarvis's $label help closes" absent jarvis_role_help_shown "$label"
    fi
    settings_close
    shots_baseline_safety expect "Jarvis disables after its $role captures" ok ipc shell setPluginEnabled vgs.jarvis false
    shots_baseline_safety expect_poll "the Jarvis $role daemon is gone" absent ipc smoke jarvisProcess
  done
  jarvis_home_lease_off
  jarvis_restore_requirements
  user_config_restore "$world/shell.json"
  shots_baseline_safety expect "the settings from before the Jarvis role scene are restored" ok ipc shell reloadConfig
}

# The label the tree's manifest gives status entry KEY.
jarvis_status_label() { # KEY
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["status"][sys.argv[2]]["label"])' "$repo/shell/plugins/vgs.jarvis/manifest.json" "$1"
}
# Whether the Jarvis service has published status entry sessionStart.
jarvis_session_reported() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get("sessionStart"); print("reported" if isinstance(v, dict) and "text" in v else "pending")'
}
# The kind of the daemon's main Jarvis reading the console draws.
jarvis_reach_kind() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get("mainReach"); print(v.get("kind", "pending") if isinstance(v, dict) else "pending")'
}

# The Jarvis page over a Jarvis home whose AGENTS.md holds a Personality
# section among other instructions, and which kendex's lock does not name:
# the row that shows the home's instructions and the Jarvis session row,
# then, where the tree reads its package drift, the Home folder step
# beside each reading, and last the console's main Jarvis line. A tree from before D126 lays its own
# package out in the folder and shows the section alone; a later tree
# shows the whole file of a home Setup set up (scripts/fixtures/jarvis/
# home.js). The daemon reads the drift of a ready home at once, through
# the J09 world's kendex stand-in (scripts/fixtures/jarvis/prepare.js),
# whose clean report reads current; the behind and kendex-missing
# readings are planted through the held provider, shaped by the tree's
# own SetupGate. A tree with the Jarvis package row (packageStep) draws
# each reading there, beside a Done Home folder step; an older one draws
# it on the Home folder step. Setup is then planted as Jarvis main and as
# a satellite of jarvis-main: an update, an AGENTS.md over its budget and
# the instructions, as the tree words them. A tree with the Replies rows
# reads the home's Technical and Style from its kendex.settings.toml
# through the package's own jarvis-env.sh config, then shows them as a
# satellite's.
scene_jarvis-home() { # MODE
  local config="$home/.config/vgshell/shell.json" folder="$home/jarvis-instructions" label rows key value kind role
  local instructions=false package=false replies=false
  grep -q '^function instructionsRow' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && instructions=true
  grep -q '^function packageStep' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && package=true
  grep -q '^function replyRows' "$repo/shell/plugins/vgs.jarvis/SetupGate.js" && replies=true
  rm -rf -- "${folder:?}"
  if "$instructions"; then
    "$node_bin" -e 'require(process.argv[1]).jarvisHome(process.argv[2], process.argv[3], { lock: false })' \
      "$repo/scripts/fixtures/jarvis/home.js" "$folder" "$repo" || fail "the Jarvis home fixture is not made"
  else
    mkdir -p -- "$folder"
  fi
  cat >"$folder/AGENTS.md" <<'AGENTS'
# Jarvis home

Read `.agents/skills/jarvis/persona.md` and follow it.

## Personality

Calm and brief. Answer in short, plain sentences.

## Work

Ask before you send a message for me.
Keep notes in memory when I say remember.
AGENTS
  if "$replies"; then
    # The home's settings, which the package's jarvis-env.sh config reads
    # with the mailbox library the home fixture puts beside the package.
    printf '[env]\nCOMMUNICATION_TECHNICAL = "on"\nJARVIS_STYLE = "friendly"\n' >"$folder/kendex.settings.toml" ||
      fail "the Jarvis home's reply choices are not written"
  fi
  jarvis_home_lease_on || fail "the Jarvis daemon's sandbox HOME lease is not written"
  jarvis_home_setting "$config" "~/jarvis-instructions"
  expect "enabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello without a restart" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the Jarvis page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the Jarvis page" 1 settings_count
  expect "the window opens the Jarvis page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready" True jarvis_page_ready
  if "$replies"; then
    # The daemon's own read of the home's choices, on Jarvis main.
    expect_poll "Technical reads the home's choice" On jarvis_status_text technical
    expect_poll "Style reads the home's choice" Friendly jarvis_status_text style
    jarvis_label_shot "jarvis-home-$1-replies-main" "$(jarvis_status_label technical)" 96
  fi
  page_setup
  expect_poll "the Jarvis Setup section draws its rows" True jarvis_setup_drawn
  key=personality
  ! "$instructions" || key=instructions
  label="$(jarvis_status_label "$key")" || fail "the instructions row's label is unreadable"
  expect_poll "the home's instructions row reads the file" Set jarvis_status_text "$key"
  # The row's label sits under the tab strip at the usual margin.
  jarvis_label_shot "jarvis-home-$1-instructions" "$label" 96
  expect_poll "the Jarvis session row reads the home" reported jarvis_session_reported
  jarvis_label_shot "jarvis-home-$1-session" "$(jarvis_status_label sessionStart)" 96
  if "$instructions"; then
    # The row the drift reading draws on: the Jarvis package row, or the
    # Home folder step of an older tree. A Done step sorts after the open
    # ones, so each shot anchors on that row's label.
    key=setupHome
    if "$package"; then
      key=setupPackage
      expect_poll "the daemon's own drift reading reaches the Jarvis package row" "Up to date" jarvis_status_text setupPackage
    else
      expect_poll "the daemon's own drift reading reaches the Home folder step" lines jarvis_home_lines
    fi
    jarvis_label_shot "jarvis-home-$1-drift-current" "$(jarvis_status_label "$key")" 96
    expect "the Jarvis status provider is held for the drift readings" held ipc smoke holdStatus service vgs.jarvis
    for kind in behind kendex-missing; do
      rows="$("$node_bin" - "$repo" "$folder" "$kind" <<'JSDRIFT'
const path = require("node:path");
const [tree, folder, kind] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const values = gate.readiness({ kind: "answered", causes: [] }, { kind: "ready", path: folder });
if (typeof gate.packageStep === "function") {
    console.log("setupHome\t" + JSON.stringify(values.setupHome));
    console.log("setupPackage\t" + JSON.stringify(gate.packageStep(kind, true, null)));
} else console.log("setupHome\t" + JSON.stringify(gate.homeDrift(values.setupHome, kind)));
JSDRIFT
)" || { fail "the $kind drift reading is unreadable"; continue; }
      while IFS=$'\t' read -r key value; do
        expect "the $kind drift reading publishes" ok ipc smoke heldStatusSet "$key" "$value"
      done <<<"$rows"
      key=setupHome
      ! "$package" || key=setupPackage
      jarvis_label_shot "jarvis-home-$1-drift-$kind" "$(jarvis_status_label "$key")" 96
    done
    for role in main satellite; do
      rows="$(jarvis_home_setup_rows "$folder" "$role")" || { fail "the Setup rows as $role are unreadable"; continue; }
      while IFS=$'\t' read -r key value; do
        expect "the Setup $key row as $role publishes" ok ipc smoke heldStatusSet "$key" "$value"
      done <<<"$rows"
      # The first screen of Setup, then the Home folder step, which sorts
      # after the open and optional rows once it reads Done.
      jarvis_anchor_shot "jarvis-home-$1-setup-$role" SectionHeader Setup
      jarvis_label_shot "jarvis-home-$1-setup-$role-home" "$(jarvis_status_label setupHome)" 96
      if [[ $role == satellite ]] && "$replies"; then
        page_details
        jarvis_label_shot "jarvis-home-$1-replies-satellite" "$(jarvis_status_label technical)" 96
        page_setup
      fi
    done
  fi
  settings_close
  expect "the Jarvis console opens on the home" ok ipc shell summon window vgs.jarvis '{}'
  expect_poll "the Jarvis console maps on the home" 1 window_count Jarvis
  expect_poll "the console reads the main Jarvis route for the home" unavailable jarvis_reach_kind
  park_pointer
  take_posed "jarvis-home-$1-console"
  expect "the Jarvis console hides" ok ipc shell hide window vgs.jarvis
  expect_poll "the Jarvis console is gone" 0 window_count Jarvis
  expect "disabling vgs.jarvis is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone" absent ipc smoke jarvisProcess
  jarvis_home_setting "$config" ""
  jarvis_home_lease_off
  rm -rf -- "${folder:?}"
}
# Setup's rows as ROLE, main or satellite (of jarvis-main), over the home
# FOLDER, KEY TAB JSON a line, shaped by the tree's own SetupGate: a
# package update, an AGENTS.md over its budget and the instructions, with
# the role row; a tree with the Replies rows adds them as that role's.
jarvis_home_setup_rows() { # FOLDER ROLE
  "$node_bin" - "$repo" "$1" "$2" <<'JSSETUPROLE'
const path = require("node:path");
const [tree, folder, role] = process.argv.slice(2);
const { load } = require(path.join(tree, "bin/lib/qml-library.js"));
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));
const gate = load(path.join(tree, "shell/plugins/vgs.jarvis/SetupGate.js"), { "qs.Commons 1.0": { PageReference } });
const home = { kind: "ready", path: folder };
const reach = role === "satellite" ? { kind: "satellite", host: "jarvis-main", reachable: true, cause: "", checkedAt: null } : { kind: "main" };
const causes = ["guidance=agents-over-budget"];
const shown = { kind: "text", lines: ["# Jarvis home"], more: false };
// A tree before the role row draws none.
const rows = typeof gate.jarvisMain === "function" ? { jarvisMain: gate.jarvisMain(reach) } : {};
if (typeof gate.packageStep === "function") {
    const copy = gate.copyOf(reach);
    const size = { kind: "read", tokens: 41000, layers: [{ layer: "home/persona", tokens: 900 }, { layer: "home/AGENTS.md", tokens: 2400 },
        { layer: "home/skills", tokens: 1300 }, { layer: "home/MEMORY.md", tokens: 700 }, { layer: "home/state", tokens: 60 }] };
    const values = gate.readiness({ kind: "answered", causes }, home, undefined, copy);
    Object.assign(rows, { setup: values.setup, setupHome: values.setupHome, setupPackage: gate.packageStep("behind", true, copy),
        startText: gate.startTextStep(size, causes, home, copy), instructions: gate.instructionsRow(shown, causes, home, copy) });
    if (typeof gate.replyRows === "function")
        Object.assign(rows, gate.replyRows({ kind: "read", technical: "on", style: "friendly" }, copy));
} else {
    // The Home folder step as the older Service.qml composed it: the
    // budget caution and the update on the one required step.
    const values = gate.readiness({ kind: "answered", causes }, home, undefined, role === "satellite");
    Object.assign(rows, { setup: values.setup, instructions: gate.instructionsRow(shown, causes, home),
        setupHome: typeof gate.homeDrift === "function" ? gate.homeDrift(values.setupHome, "behind") : values.setupHome });
}
for (const [key, value] of Object.entries(rows)) console.log(key + "\t" + JSON.stringify(value));
JSSETUPROLE
}
# The text of status entry KEY of the Jarvis service, or "pending".
jarvis_status_text() { # KEY
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get(sys.argv[1]); print(v["text"] if isinstance(v, dict) and "text" in v else "pending")' "$1"
}
# "lines" once the Home folder step draws a reading's line.
jarvis_home_lines() {
  ipc smoke jarvisProcess | py_reply 'import json,sys; v=json.load(sys.stdin)["status"].get("setupHome"); print("lines" if isinstance(v, dict) and v.get("lines") else "pending")'
}

# A command below its version floor on the Jarvis page. The daemon's world
# copies its stand-ins when the daemon starts (scripts/lib/jarvis-env.sh),
# so its Pi is written before Jarvis is enabled, and the shell's scan reads
# the same program from the sandbox PATH. Pi's folder is added to the
# account list by hand and chosen as the AI model. The notice is raised as
# the Requirements section's Install all missing raises it, through the
# Settings window's installRequirements; a notice that does not show fails
# the scene and takes no notice shot.
# Its step is then run: the stand-in terminal runs
# the update as `true`, which ends with code 0, the driver stays below its
# floor, and the last shot is the notice that comes back.
scene_outdated() { # MODE
  local state="$home/.local/state/vgshell/jarvis" pi_dir="$home/.pi/agent" config="$home/.config/vgshell/shell.json"
  local pkg_real="$sandbox/outdated-vgshell-pkg.real" world_pi="$sandbox/jarvis-world/standins/pi" pi_line="$sandbox/jarvis-world/pi-version"
  local accounts_before="$sandbox/outdated-accounts-before" brain
  jarvis_setup_requirements
  printf '#!/bin/sh\necho "agent-browser 0.37.9"\n' >"$shim/agent-browser" && chmod 755 "$shim/agent-browser" || fail "the driver stand-in is not written"
  printf '1.0.2\n' >"$pi_line"
  printf '#!/bin/bash\n[[ $# == 1 && $1 == --version ]] || exit 2\nexec cat %q\n' "$pi_line" >"$world_pi" && chmod 755 "$world_pi" && cp -- "$world_pi" "$shim/pi" ||
    fail "the Pi stand-ins are not written"
  mkdir -p -- "$pi_dir" "$state" "$sandbox/outdated-no-path" && printf '{}\n' >"$pi_dir/auth.json" || fail "the Pi folder is not written"
  rm -f -- "${accounts_before:?}"
  [[ ! -e $state/accounts.json ]] || cp -- "$state/accounts.json" "$accounts_before"
  python3 - "$state/accounts.json" "$pi_dir" <<'PY' || fail "the Pi folder is not added to the account list"
import json,os,sys
held=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else []
open(sys.argv[1],"w").write(json.dumps(held + [{"provider": "pi", "directory": sys.argv[2], "label": "setup"}]))
PY
  cp -- "$repo/bin/vgshell-pkg" "$pkg_real"
  pkg_stub '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"}],"sources":[{"id":"mise","binary":"mise"}]}'
  tree_rescan "the outdated scene's stand-ins are scanned"
  brain="$(env -i PATH="$sandbox/outdated-no-path" HOME="$home" XDG_STATE_HOME="$home/.local/state" XDG_CONFIG_HOME="$home/.config" \
    XDG_DATA_HOME="$home/.local/share" "$node_bin" "$repo/shell/plugins/vgs.jarvis/backend/accounts.js" --tree "$repo" list |
    py_reply 'import json,sys; print(next(a["id"] for a in json.load(sys.stdin) if a["source"].get("directory")==sys.argv[1]))' "$pi_dir")" ||
    fail "the account helper lists no id for the Pi folder"
  outdated_brain "$config" "$brain"
  expect "enabling vgs.jarvis for the outdated scene is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the Jarvis daemon answers hello over the outdated stand-ins" ready jarvis_started
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "the Settings window opens for the outdated scene" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the outdated scene" 1 settings_count
  expect "the window opens the Jarvis page for the outdated scene" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown for the outdated scene" '"vgs.jarvis"' settings_page
  page_details
  expect_poll "the Jarvis page shows its daemon ready over the outdated stand-ins" True jarvis_page_ready
  jarvis_label_shot "outdated-$1-driver" "Browser driver"
  "$has_setup_tab" || jarvis_label_shot "outdated-$1-requirement" agent-browser
  page_setup
  ! "$has_setup_tab" || jarvis_label_shot "outdated-$1-requirement" agent-browser
  expect_poll "the Jarvis Setup section draws its rows for the outdated scene" True jarvis_setup_drawn
  jarvis_anchor_shot "outdated-$1-setup" SectionHeader Setup
  expect "Install all missing is answered for the outdated scene" ok ipc smoke invokeInstance "$settings_kind" vgs.settings installRequirements vgs.jarvis
  expect_poll "Jarvis's requirement notice shows for the outdated scene" 1 layer_count vgs:notice
  if [[ $(layer_count vgs:notice) == 1 ]]; then
    park_pointer
    take "outdated-$1-notice"
    terminal_stand_in
    forget_record
    expect_poll "the driver's notice holds the keyboard for its step" true ipc smoke noticeFocused
    type_keys -k Return || fail "Enter on the driver's notice failed"
    expect_poll "the driver's notice is back after a run that changed nothing" back outdated_notice_back
    take "outdated-$1-notice-unchanged"
  fi
  close_notices
  settings_close
  expect "disabling vgs.jarvis after the outdated scene is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after the outdated scene" absent ipc smoke jarvisProcess
  outdated_brain "$config" ""
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  rm -f -- "${shim:?}/agent-browser" "${shim:?}/pi" "${world_pi:?}" "${pi_line:?}" "${state:?}/accounts.json"
  [[ ! -e $accounts_before ]] || cp -- "$accounts_before" "$state/accounts.json"
  rm -f -- "${pi_dir:?}/auth.json"
  jarvis_restore_requirements
}
# `back` once the notice's step reached the terminal, its run ended and
# the notice shows again with no run in flight.
outdated_notice_back() {
  local calls idle layers
  calls="$(recorded)" || return
  idle="$(key_idle core/requirements-update)" || return
  layers="$(layer_count vgs:notice)" || return
  [[ $calls != absent && $idle == idle && $layers == 1 ]] || { echo waiting; return 0; }
  ipc shell lent | py_reply 'import json,sys; s=json.load(sys.stdin)["notices"]["shown"]; print("back" if s is not None and not s["installing"] else "waiting")'
}
jarvis_backup_choice_accounts() { # plant|restore BACKUP
  local mode="$sandbox/jarvis-world/account-mode"
  [[ $1 == plant || $1 == restore ]] || fail "unknown Jarvis backup account action: $1"
  if [[ $1 == plant ]]; then
    rm -f -- "$2"
    [[ ! -e $mode ]] || cp -- "$mode" "$2"
    printf 'copilot\n' >"$mode" || fail "the Jarvis backup account mode is not written"
  else
    if [[ -e $2 ]]; then
      cp -- "$2" "$mode"
    else
      rm -f -- "$mode"
    fi
  fi
}
# jarvis_backups plant|clear: write the Jarvis backup model list in the
# shell.json rows Jarvis reads, then reload it.
jarvis_backups() {
  local config="$home/.config/vgshell/shell.json" ids
  [[ $1 == plant || $1 == clear ]] || fail "unknown Jarvis backup model action: $1"
  jarvis_ships_backups || return 0
  if [[ $1 == plant ]]; then
    ids="$(jarvis_brain_choice_ids)" || fail "the Jarvis AI model choices are unreadable"
    [[ $ids != waiting ]] || fail "the Jarvis AI model choice list has fewer than two rows"
  fi
  python3 - "$config" "$1" ${ids:+$ids} <<'PY' || fail "the Jarvis backup model setting is not written"
import json, os, re, sys
config, action, *ids = sys.argv[1:]
value = json.load(open(config)) if os.path.exists(config) else {"version": 2}
row = next((r for r in value.setdefault("plugins", []) if r["id"] == "vgs.jarvis"), None)
if row is None:
    row = {"id": "vgs.jarvis"}
    value["plugins"].append(row)
targets = [row]
if action == "plant":
    fallbacks = [{"name": f"backup-{i + 1}", "brain": ids[i], "model": ""} for i in range(2)]
    name_pattern = re.compile(r"^[a-z0-9][a-z0-9-]*$")
    if any(not name_pattern.match(item["name"]) for item in fallbacks):
        raise SystemExit("name-pattern")
    for target in targets:
        target["fallbacks"] = fallbacks
else:
    for target in targets:
        target.pop("fallbacks", None)
open(config, "w").write(json.dumps(value))
PY
  "$node_bin" - "$repo" "$config" <<'NODE' || fail "the Jarvis backup model list does not fit the manifest"
const fs = require("fs");
const path = require("path");
const { load } = require(path.join(process.argv[2], "bin/lib/qml-library.js"));
const logic = load(path.join(process.argv[2], "shell/Core/PluginLogic.js"));
const manifest = JSON.parse(fs.readFileSync(path.join(process.argv[2], "shell/plugins/vgs.jarvis/manifest.json"), "utf8"));
const config = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
const row = config.plugins.find(entry => entry.id === "vgs.jarvis") || {};
const value = Object.prototype.hasOwnProperty.call(row, "fallbacks") ? row.fallbacks : [];
const refused = logic.settingRefusal(manifest, "fallbacks", value);
if (refused !== "") { console.error(refused); process.exit(1); }
NODE
  expect "the Jarvis backup model setting is delivered" ok ipc shell reloadConfig
}

# outdated_brain CONFIG BRAIN: the Jarvis AI model setting in the user's
# shell.json, "" for none, delivered by a reload.
outdated_brain() {
  python3 - "$1" "$2" <<'PY' || fail "the Jarvis AI model setting is not written"
import json,os,sys
value=json.load(open(sys.argv[1])) if os.path.exists(sys.argv[1]) else {"version": 2}
row=next((r for r in value.setdefault("plugins",[]) if r["id"]=="vgs.jarvis"),None)
if row is None:
    row={"id":"vgs.jarvis"}; value["plugins"].append(row)
if sys.argv[2]: row["brain"]=sys.argv[2]
else: row.pop("brain",None)
open(sys.argv[1],"w").write(json.dumps(value))
PY
  expect "the Jarvis AI model setting is delivered" ok ipc shell reloadConfig
}
scene_jarvis-causes() { # MODE
  local phase cause slug label
  phase=after
  tree_has shell/plugins/vgs.jarvis/Service.qml "Gate.startStatus(" || phase=before
  expect "enabling vgs.jarvis for cause sheets is allowed" ok ipc shell setPluginEnabled vgs.jarvis true
  expect "vgs.jarvis is placed for cause sheets" ok ipc shell setPluginPlaced vgs.jarvis true
  expect_poll "the Jarvis service exists for cause sheets" True record_exists vgs.jarvis
  expect_poll "the Jarvis daemon is settled for cause sheets" ready jarvis_started
  expect "the Jarvis status provider is held for cause sheets" held ipc smoke holdStatus service vgs.jarvis
  close_notices
  expect "the Settings window opens for Jarvis cause sheets" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Jarvis cause sheets" 1 settings_count
  expect "the window opens the Jarvis page for cause sheets" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin vgs.jarvis
  expect_poll "the Jarvis page is shown for cause sheets" '"vgs.jarvis"' settings_page
  page_setup
  for row in \
    "hello-timeout|jarvis: hello=timeout|Hello timeout" \
    "node-too-old|jarvis: node=20.19.5 need=22|Node too old" \
    "daemon-exit|jarvis: daemon=exit code=1 status=0|Daemon exit" \
    "wire-defect|jarvis: protocol=identity|Wire defect" \
    "local-voice|speech=local-ready-timeout|Local voice not ready" \
    "probe-timeout|setup=probe-timeout|Probe timeout"; do
    IFS='|' read -r slug cause label <<<"$row"
    expect "the Jarvis $label cause is planted" ok jarvis_plant_cause "$cause" "$phase"
    hover_widget "the pointer rests on Jarvis for $label" vgs.jarvis || continue
    expect_poll "the Jarvis tooltip opens for $label" true tooltip_opened vgs.jarvis
    take_posed "jarvis-causes-$1-$phase-$slug-widget"
    park_pointer
    expect_poll "the Jarvis tooltip closes for $label" false tooltip_opened vgs.jarvis
    jarvis_anchor_shot "jarvis-causes-$1-$phase-$slug-setup" SectionHeader Setup
  done
  settings_close
  expect "disabling vgs.jarvis after cause sheets is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after cause sheets" absent ipc smoke jarvisProcess
}

voice_level_flowing() { ipc smoke readInstance service vgs.voice level | py_reply 'import json,sys; print(str(json.load(sys.stdin) > 0).lower())'; }

scene_dictation-setup() { # MODE
  local mode="$1" phase=after key=core/dictation-setup holder=acme.dictation
  local target_store
  if [[ ! -x $repo/bin/vgshell-dictation ]]; then
    phase=before key=vgs.voice/setup holder=vgs.voice
  fi
  # Other scenes prepare reload targets before this scene runs. Keep them
  # out of the gum-only apply, and restore them even when capture returns early.
  target_store="$(mktemp -d "$sandbox/dictation-setup-targets.XXXXXX")" || { fail "dictation-setup: target storage could not be made"; return; }
  if ! mv -- "$repo/themes/targets" "$target_store/targets"; then
    rmdir -- "$target_store"
    fail "dictation-setup: theme targets could not be held"
    return
  fi
  if [[ -e $shim/gum || -L $shim/gum ]]; then
    mv -- "$shim/gum" "$target_store/gum"
  fi
  if mkdir -- "$repo/themes/targets"; then
    dictation_setup_capture "$mode" "$phase" "$key" "$holder"
  else
    fail "dictation-setup: gum's target directory could not be made"
  fi
  expect "the setup holder disables" ok ipc shell setPluginEnabled "$holder" false
  expect_poll "the setup holder is gone" False record_exists "$holder"
  rm -f -- "$shim/gum" "$shim/voxtype" "$shim/wtype"
  if [[ -e $target_store/gum || -L $target_store/gum ]]; then
    mv -- "$target_store/gum" "$shim/gum"
  fi
  terminal_stand_in
  rm -rf -- "${repo:?}/themes/targets"
  mv -- "$target_store/targets" "$repo/themes/targets"
  rmdir -- "$target_store"
}

dictation_setup_capture() { # MODE PHASE KEY HOLDER
  local mode="$1" phase="$2" key="$3" holder="$4"
  local kitty_bin gum_bin bg fg theme_name
  kitty_bin="$(command -v kitty)" && gum_bin="$(command -v gum)" || { fail "dictation-setup: kitty or gum is missing"; return; }
  cp -- "$repo/scripts/smoke/fixtures/voxtype/voxtype" "$shim/voxtype"
  cp -- "$repo/scripts/smoke/fixtures/voxtype/wtype" "$shim/wtype"
  chmod 755 "$shim/voxtype" "$shim/wtype"
  rescan "the dictation setup stand-ins are scanned"
  shots_baseline_safety expect "the setup scene resolves only its voxtype stand-in" "$shim/voxtype" shell_resolves voxtype
  if [[ $phase == after ]]; then
    mkdir -p -- "$home/.config/vgshell/plugins/acme.dictation"
    cp -R -- "$fixtures/acme.dictation/." "$home/.config/vgshell/plugins/acme.dictation/"
    rescan "the setup holder is scanned"
  fi
  expect "the setup holder enables over stand-ins" ok ipc shell setPluginEnabled "$holder" true
  expect_poll "the setup holder is built" True record_exists "$holder"
  expect "the setup Settings window enables" ok ipc shell setPluginEnabled vgs.settings true
  expect_poll "the setup Settings window is built" True record_exists vgs.settings
  close_notices

  # Only gum is applied: terminal reload targets can signal host terminals.
  cp -RT -- "$fixture_targets/gum" "$repo/themes/targets/gum" || { fail "dictation-setup: gum's theme target is not copied"; return; }
  set_mode "$mode" || { fail "dictation-setup: the requested capture mode is not published"; return; }
  theme_name="$(ipc smoke themeName)" || { fail "dictation-setup: the theme is unreadable"; return; }
  if [[ $theme_name != vgs ]]; then
    mkdir -p -- "$home/.config/vgshell/themes/$theme_name"
    cp -- "$theme_file" "$home/.config/vgshell/themes/$theme_name/theme.json"
  fi
  sandbox_vgshell theme apply "$theme_name" >/dev/null || { fail "dictation-setup: gum's theme did not apply"; return; }
  bg="$(ipc smoke themeValue color.background)" fg="$(ipc smoke themeValue color.text)"
  python3 - "$bg" "$fg" "$sandbox/dictation-setup-kitty.conf" <<'PY' || { fail "dictation-setup: terminal colours are unreadable"; return; }
import json,sys
background,foreground=("#"+json.loads(v)[-6:] for v in sys.argv[1:3])
with open(sys.argv[3],"w") as out:
    out.write(f"background {background}\nforeground {foreground}\nconfirm_os_window_close 0\nshell_integration disabled\nenable_audio_bell no\n")
PY
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'marker=%q gum=%q\n' "$sandbox/dictation-setup-confirm" "$gum_bin"
    printf '[[ ${1:-} != confirm ]] || : >"$marker"\nexec "$gum" "$@"\n'
  } >"$shim/gum"
  chmod 755 "$shim/gum"
  rm -f -- "$sandbox/dictation-setup-confirm"
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'display_client=%q\n' "$sandbox/display-client"
    printf 'kitty=%q config=%q presenter=%q key=%q core=%q voice=%q\n' "$kitty_bin" "$sandbox/dictation-setup-kitty.conf" "$tui_self" "$key" "$core_vgshell" "$repo/shell/plugins/vgs.voice/tui/setup.sh"
    cat <<'EOF'
app_id="" title=""
while [[ $# -gt 0 && $1 != -- ]]; do
  case "$1" in --app-id=*) app_id="${1#*=}" ;; --title=*) title="${1#*=}" ;; *) exit 70 ;; esac
  shift
done
[[ $# -gt 0 ]] || exit 70
shift
[[ ${1:-} == "$presenter" && ${2:-} == present ]] || exit 70
run=("$@") plugin="" dir="" record=""
shift 2
while [[ $# -ge 2 && $1 != -- ]]; do
  case "$1" in --plugin) plugin="$2" ;; --dir) dir="$2" ;; --record) record="$2" ;; esac
  shift 2
done
[[ ${1:-} == -- && $record == "$key" ]] || exit 70
shift
if [[ $key == core/dictation-setup ]]; then
  [[ $# -eq 3 && $1 == "$core" && $2 == dictation && $3 == setup && -z $plugin && -z $dir ]] || exit 70
else
  [[ $# -eq 1 && $1 == tui/setup.sh && $plugin == vgs.voice && $dir == /* && -f $dir/tui/setup.sh && ! -L $dir/tui/setup.sh ]] || exit 70
  cmp -s -- "$voice" "$dir/tui/setup.sh" || exit 70
fi
# kitty's documented --class retains the core's floating size class.
# https://sw.kovidgoyal.net/kitty/invocation/
exec "$display_client" "$kitty" --config "$config" --class "$app_id" --title "$title" "${run[@]}"
EOF
  } >"$tui_terminal"
  chmod 755 "$tui_terminal"
  capture_terminal_ready
  expect "the setup Settings window opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the setup Settings window maps" 1 settings_count
  if [[ $phase == before ]]; then
    shots_baseline_safety expect "Voice's Set up opens" ok settings_open_tui vgs.voice setup
  else
    expect "the setup holder's page opens" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.dictation
    settings_setup || { fail "dictation-setup: the Setup tab did not open"; return; }
    settings_press --type RowAction "Set up" || { fail "dictation-setup: Set up did not open"; return; }
  fi
  settings_close
  dictation_setup_confirm() { [[ -e $sandbox/dictation-setup-confirm ]] && echo asking || echo waiting; }
  expect_poll "the setup terminal asks for the model download" asking dictation_setup_confirm
  dictation_setup_windows() { hypr -j clients | py_reply 'import json,sys; print(sum(c["class"] == "org.vgs.tui" and c["mapped"] for c in json.load(sys.stdin)))'; }
  expect_poll "the floating setup terminal maps" 1 dictation_setup_windows
  dictation_setup_floating() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(str(len(c)==1 and c[0]["floating"]).lower())'; }
  expect "the setup terminal floats" true dictation_setup_floating
  park_pointer
  take_posed "dictation-setup-$mode-$phase-confirm"
  local address
  address="$(hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui" and c["mapped"]]; print(c[0]["address"] if len(c)==1 else "none")')"
  [[ $address == 0x* ]] || { fail "dictation-setup: the floating terminal is unreadable"; return; }
  expect "the setup terminal closes before any download" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  expect_poll "the core sees the closed setup run" idle key_idle "$key"
}

# Voice's Set up as a first-time user meets it. A tree whose Voice requires
# voxtype and its bridge raises their requirement notice when the scene
# enables Voice without them; that notice closes with Not now before the
# shots. Without voxtype, Set up on
# the Settings window raises the core's requirement notice, which a stand-in
# bin/vgshell-pkg answers with pacman and paru, so voxtype's AUR package
# shows whatever the host runs; Escape closes it and drops the Set up it
# owed. Then a voxtype stand-in reports the speech model missing, Set up
# runs, the stand-in terminal runs `true` for the script (harness.sh's
# terminal_stand_in) and the run ends with code 0. A tree whose Voice names
# capability toasts is shot once the core toast for that end shows; one
# whose Voice names notify once Voice's card shows in vgs.notifications,
# which the scene enables with Silence off for it; an older one after a
# bounded wait. Voice's Settings page is shot without voxtype and once the
# stand-ins report the model installed and a systemctl stand-in the
# service enabled and running, scrolled so the Setup tab's sections are
# whole in view. A tree whose Voice dictates through the core
# (voice_dictates) has no Set up screen of its own: its setup entry's step
# raises the notice without voxtype and opens the core's dictation setup
# with it, over the smoke's voxtype stand-in, and its page reads Ready
# once that stand-in reports the model. A tree whose Voice hides its setup
# state without voxtype offers no step then: the Requirements section's
# Install all missing raises the notice, and the page draws no chip. A
# tree whose Voice puts its setup state in the Setup group is shot once
# the section draws its chip. Enablement, stand-ins and the package script
# are put back, and the Settings window is hidden again.
scene_voice-setup() { # MODE
  local voice_scene_failures="$failures"
  local voice_found settings_found notes_found=True silence_found=false pkg_real="$sandbox/voice-setup-vgshell-pkg.real" systemctl_saved="$sandbox/voice-setup-systemctl.saved" stood=() command before notifies=false missing_chip="Requirements missing" missing_press=voice_setup_press
  voice_setup_key=vgs.voice/setup
  if voice_dictates; then
    voice_setup_key=core/dictation-setup
    missing_chip="Setup needed"
  fi
  if tree_has shell/plugins/vgs.voice/VoiceLogic.js "hidden: true"; then
    missing_chip=none
    missing_press=voice_install_press
  fi
  voice_found="$(plugin_enabled vgs.voice)" || voice_found=unread
  settings_found="$(plugin_enabled vgs.settings)" || settings_found=unread
  [[ $voice_found == True || $voice_found == False ]] || fail "vgs.voice's enablement is unreadable before the Voice setup scene: $voice_found"
  [[ $settings_found == True || $settings_found == False ]] || fail "vgs.settings' enablement is unreadable before the Voice setup scene: $settings_found"
  if grep -qF '"notify"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    notifies=true
    notes_found="$(plugin_enabled vgs.notifications)" || notes_found=unread
    [[ $notes_found == True || $notes_found == False ]] || fail "vgs.notifications' enablement is unreadable before the Voice setup scene: $notes_found"
    if [[ $notes_found == False ]]; then
      expect "enabling vgs.notifications for the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.notifications true
      expect_poll "vgs.notifications is built for the Voice setup scene" True record_exists vgs.notifications
    fi
    # The status function registers once the store is read, after the
    # plugin is built: 10 s at most, polled as expect_poll polls.
    for _ in $(seq 1 50); do
      silence_found="$(voice_setup_silence)" || silence_found=unread
      [[ $silence_found == unread || $silence_found == empty ]] || break
      sleep 0.2
    done
    [[ $silence_found == true || $silence_found == false ]] || fail "Silence is unreadable before the Voice setup scene: $silence_found"
    [[ $silence_found == false ]] || expect "Silence goes off for the Voice setup scene" off notes silence off
  fi
  # Voice's required commands but voxtype and its bridge stand in where the
  # shell finds none; a tree whose Voice requires those two raises their
  # notice on the enable, which closes before Set up.
  for command in wtype wl-copy; do
    [[ $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 0\n' >"$shim/$command"
    chmod 755 "$shim/$command"
    stood+=("$command")
  done
  cp -- "$repo/bin/vgshell-pkg" "$pkg_real"
  pkg_stub '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[{"id":"aur","binary":"paru"}],"sources":[]}'
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge"
  rescan "the Voice setup scene's commands are scanned"
  expect_poll "voxtype is missing for the Voice setup dialog" missing voice_setup_requirement voxtype
  if [[ $settings_found == False ]]; then
    expect "enabling vgs.settings for the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.settings true
    expect_poll "vgs.settings is built for the Voice setup scene" True record_exists vgs.settings
  fi
  expect "enabling vgs.voice without voxtype is allowed" ok ipc shell setPluginEnabled vgs.voice true
  expect_poll "vgs.voice is built without voxtype" True record_exists vgs.voice
  voice_enable_notice_closed "enabling Voice without voxtype"
  expect "no notice shows before Set up" null notice_shown

  "$missing_press" "the Voice setup dialog"
  expect_poll "voxtype's install raises Voice's notice" '"vgs.voice"' notice_plugin
  expect_poll "Voice's notice maps its surface" 1 layer_count vgs:notice
  expect_poll "Voice's notice holds the keyboard" true ipc smoke noticeFocused
  park_pointer
  voice_take "voice-setup-$1-dialog"
  type_keys -k Escape || fail "sending Escape to Voice's notice failed"
  expect_poll "Escape closes Voice's notice" 0 layer_count vgs:notice
  voice_setup_page "Voice's page without voxtype" "voice-setup-$1-page-missing" "$missing_chip"

  if voice_dictates; then
    voice_stand_ins
  else
    cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'status --follow --extended --format json') printf '{"state":"idle"}\n'; exec sleep infinity ;;
  'config get engine --json') printf '{"value":"parakeet"}\n' ;;
  'config get parakeet.model --json') printf '{"value":"parakeet-tdt-0.6b-v3"}\n' ;;
  'info models --json') printf '{"engines":{"parakeet":{"models":[{"name":"parakeet-tdt-0.6b-v3","installed":false,"downloadable":true,"download_arg":"parakeet-tdt-0.6b-v3"}],"default":"parakeet-tdt-0.6b-v3"}},"verified":true}\n' ;;
  'info engines --json') printf '[{"name":"parakeet","compiled":true,"active":true}]\n' ;;
esac
EOF
    chmod 755 "$shim/voxtype"
  fi
  rescan "the voxtype stand-in is scanned"
  expect_poll "Voice finds the voxtype stand-in" true ipc smoke readInstance service vgs.voice voxtypePresent
  if voice_dictates; then
    expect_poll "the core waits for the missing fixture model" "absent idle" voice_daemon
    expect_poll "Voice offers Set up while the model is missing" setup voice_setup_wanted
    voice_setup_page "Voice's page with Set up offered" "voice-setup-$1-page-needed" "Setup needed"
  fi
  terminal_stand_in
  capture_terminal_ready
  before="$(voice_setup_run)" || before=unread
  : >"$voice_model_installed"
  voice_setup_press "the Voice setup run"
  expect_poll "the Set up run ends with code 0" 0 voice_setup_code "$before"
  if grep -qF '"toasts"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    expect_poll "the finished Set up shows Voice's toast" 1 voice_setup_toasts
  elif [[ $notifies == true ]]; then
    expect_poll "the finished Set up shows Voice's notification" 1 voice_setup_cards
  elif voice_dictates; then
    # The run's end with code 0 starts the core's daemon again, and Voice
    # sends no message of its own.
    expect_poll "the core's daemon is ready after the Set up run" "ready idle" voice_daemon
  else
    # A tree from before the toast: a short bounded wait, 2 s, for the
    # page and the bar to settle after the run.
    for _ in $(seq 1 10); do [[ $(voice_setup_toasts) == 0 ]] || break; sleep 0.2; done
  fi
  park_pointer
  voice_take "voice-setup-$1-done"

  # The toast or the notification goes before the page's shot and the next
  # mode's dialog, so no shot holds it twice; the notification leaves the
  # History too, so no later shot shows it there.
  if [[ $notifies == true ]]; then
    expect "Voice's notification is dismissed" ok notes dismiss-all
    expect_poll "Voice's notification is gone after the Voice setup run" 0 on_screen
    expect "the history clears after the Voice setup run" ok notes clear-history
  elif ! voice_dictates; then
    expect_poll "Voice's toast is gone after the Voice setup run" 0 voice_setup_toasts
  fi
  # Ready: the stand-in reports its version and the model installed, and,
  # for a tree whose Voice probes a user unit, a systemctl stand-in, over
  # whichever the sandbox holds, the service enabled and running.
  if voice_dictates; then
    : >"$voice_model_installed"
    rescan "the ready stand-in is scanned"
    expect_poll "Voice reads its setup ready" none voice_setup_wanted
  else
    cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  '--version') printf 'voxtype 1.1.0\n' ;;
  'status --follow --extended --format json') printf '{"state":"idle"}\n'; exec sleep infinity ;;
  'config get engine --json') printf '{"value":"parakeet"}\n' ;;
  'config get parakeet.model --json') printf '{"value":"parakeet-tdt-0.6b-v3"}\n' ;;
  'info models --json') printf '{"engines":{"parakeet":{"models":[{"name":"parakeet-tdt-0.6b-v3","installed":true,"downloadable":true,"download_arg":"parakeet-tdt-0.6b-v3"}],"default":"parakeet-tdt-0.6b-v3"}},"verified":true}\n' ;;
  'info engines --json') printf '[{"name":"parakeet","compiled":true,"active":true}]\n' ;;
esac
EOF
    rm -f -- "$systemctl_saved"
    if [[ -e $shim/systemctl ]]; then mv -- "$shim/systemctl" "$systemctl_saved"; fi
    cat >"$shim/systemctl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  '--user is-enabled voxtype') printf 'enabled\n' ;;
  '--user is-active voxtype') printf 'active\n' ;;
esac
EOF
    chmod 755 "$shim/voxtype" "$shim/systemctl"
    rescan "the ready stand-ins are scanned"
    expect_poll "Voice reads its setup ready" False voice_setup_wanted
  fi
  voice_setup_page "Voice's page once set up" "voice-setup-$1-page-ready" "Ready"
  if [[ $voice_found == False ]]; then
    expect "disabling vgs.voice after the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.voice false
    expect_poll "vgs.voice is gone after the Voice setup scene" False record_exists vgs.voice
  fi
  if [[ $settings_found == False ]]; then
    expect "disabling vgs.settings after the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.settings false
    expect_poll "vgs.settings is gone after the Voice setup scene" False record_exists vgs.settings
  fi
  [[ $silence_found != true ]] || expect "Silence goes back on after the Voice setup scene" on notes silence on
  if [[ $notes_found == False ]]; then
    expect "disabling vgs.notifications after the Voice setup scene is allowed" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "vgs.notifications is gone after the Voice setup scene" False record_exists vgs.notifications
  fi
  voice_stand_ins_removed
  if ! voice_dictates; then
    rm -f -- "${shim:?}/systemctl"
    if [[ -e $systemctl_saved ]]; then mv -- "$systemctl_saved" "$shim/systemctl"; fi
  fi
  for command in "${stood[@]}"; do rm -f -- "${shim:?}/$command"; done
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  rescan "the Voice setup scene's stand-ins are removed"
}
# voice_setup_press LABEL: Set up pressed on the Settings window, through
# the manager's openTui as its Setup button hands it on (harness.sh's
# settings_open_tui), or, for a tree whose Voice dictates through the
# core, through the manager's act on the setup entry (settings_act), then
# the window hidden, so the shot shows what the press raised over the
# desktop.
voice_setup_press() { # LABEL
  expect "$1: the Settings window opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "$1: the Settings window maps" 1 settings_count
  if voice_dictates; then
    shots_baseline_safety expect "$1: the setup step is answered" ok settings_act vgs.voice setup
  else
    shots_baseline_safety expect "$1: Set up is answered" ok settings_open_tui vgs.voice setup
  fi
  settings_close
}
# voice_install_press LABEL: Install all missing pressed for Voice on the
# Settings window, through the manager's installRequirements as the
# Requirements section's button hands it on, then the window hidden.
voice_install_press() { # LABEL
  expect "$1: the Settings window opens" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "$1: the Settings window maps" 1 settings_count
  expect "$1: Install all missing is answered" ok ipc smoke invokeInstance "$settings_kind" vgs.settings installRequirements vgs.voice
  settings_close
}
# voice_setup_page LABEL SHOT CHIP: the Settings window opened on Voice's
# page, scrolled so the Setup tab's sections, the button row included, are
# in view once every status row is reported, shot as SHOT with the pointer
# parked, then hidden. On a tree whose Voice puts its setup
# state in the Setup group, the shot waits for the section's chip to read
# CHIP; an older tree draws none.
voice_setup_page() { # LABEL SHOT CHIP
  expect "$1: the Settings window opens on Voice's page" ok ipc shell summon "$settings_kind" vgs.settings '{"plugin":"vgs.voice"}'
  expect_poll "$1: the Settings window maps" 1 settings_count
  expect_poll "$1: Voice's page is shown" '"vgs.voice"' settings_page
  if [[ $3 == none ]]; then
    expect_poll "$1: Voice publishes setup and otherService without voxtype" '["otherService", "setup"]' voice_setup_status_keys
  fi
  expect_poll "$1: Voice's status is reported" True page_reported vgs.voice
  page_setup
  if grep -qF '"group": "Setup"' "$tree/shell/plugins/vgs.voice/manifest.json"; then
    expect_poll "$1: the Setup section's chip reads $3" "$3" voice_setup_chip
  fi
  voice_setup_reveal || fail "$1: the Setup tab's sections could not be scrolled into view"
  expect_poll "$1: the Setup tab's sections, their buttons included, are in view" in-view voice_setup_in_view
  park_pointer
  voice_take "$2"
  settings_close
}
voice_setup_status_keys() { ipc smoke readInstance "$settings_kind" vgs.settings plugins | py_reply 'import json,sys; r=[p for p in json.load(sys.stdin) if p["id"] == "vgs.voice"]; print(json.dumps(sorted(s["key"] for s in r[0]["status"])) if len(r) == 1 else "absent")'; }
# voice_setup_span: the Setup tab's shown sections, Status, Setup and
# Requirements, as one span, [top, bottom, contentY, height] as the
# probe's sectionSpan reads each: the least top and the greatest bottom;
# `absent` while none shows.
voice_setup_span() {
  local title span spans=()
  for title in Status Setup Requirements; do
    span="$(ipc smoke sectionSpan "$settings_kind" vgs.settings "$title")" || return 1
    [[ $span == \[* ]] && spans+=("$span")
  done
  python3 -c 'import json,sys
s = [json.loads(v) for v in sys.argv[1:]]
print(json.dumps([min(v[0] for v in s), max(v[1] for v in s), s[0][2], s[0][3]]) if s else "absent")' "${spans[@]}"
}
# voice_setup_reveal: the page's scroll area moved, through the probe's
# scrollTo, so the Setup tab's sections' top and their bottom, the button
# row, both lie in view: as far as their bottom needs, never past their top.
voice_setup_reveal() {
  local span y
  span="$(voice_setup_span)" && [[ $span == \[* ]] || return 1
  y="$(python3 -c 'import json,sys; top, bottom, _, height = json.loads(sys.argv[1]); print(int(min(top, max(0, bottom - height))))' "$span")" || return 1
  ipc smoke scrollTo "$settings_kind" vgs.settings "$y" >/dev/null
}
# `in-view` once the Setup tab's sections lie whole in the page's view,
# else their span.
voice_setup_in_view() { voice_setup_span | py_reply 'import json,sys; t=sys.stdin.read(); s=json.loads(t) if t.startswith("[") else None; print("in-view" if s is not None and s[0] >= s[2] - 0.5 and s[1] <= s[2] + s[3] + 0.5 else t.strip())'; }
# The first chip text of the page's Status and Setup sections, `none`
# when they draw none: the probe's setupSection answers `absent` while
# neither shows, as Voice's page draws only Requirements then.
voice_setup_chip() {
  local reply
  reply="$(ipc smoke setupSection "$settings_kind" vgs.settings)" || return 1
  if [[ $reply == absent ]]; then echo none; return 0; fi
  py_reply 'import json,sys; c=json.load(sys.stdin)["chips"]; print(c[0][0] if c else "none")' <<<"$reply"
}
# Whether Voice's own setup state offers Set up, as its service holds it.
voice_setup_wanted() { ipc smoke readInstance service vgs.voice setupValue | py_reply 'import json,sys; a=json.load(sys.stdin).get("action"); print("none" if a == "" else a)'; }
voice_setup_requirement() { ipc shell listPlugins | py_reply 'import json,sys; print([r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.voice" for r in p["requirements"] if r["name"] == sys.argv[1]][0])' "$1"; }
# The run id of Set up's last ended run, or `none`.
voice_setup_run() { ipc shell lent | py_reply 'import json,sys; r=json.load(sys.stdin)["tui"]["runs"].get(sys.argv[1]) or {}; e=r.get("ended"); print(e["run"] if e else "none")' "$voice_setup_key"; }
# The code of Set up's ended run once it is another run than BEFORE and no
# run of the key is live, else `pending`.
voice_setup_code() { # BEFORE
  ipc shell lent | py_reply 'import json,sys; r=json.load(sys.stdin)["tui"]["runs"].get(sys.argv[2]) or {}; e=r.get("ended"); print(e["code"] if e and e["run"] != sys.argv[1] and r.get("running") is None else "pending")' "$1" "$voice_setup_key"
}
voice_setup_toasts() { ipc shell lent | py_reply 'import json,sys; t=json.load(sys.stdin)["toasts"]; print(sum(r["plugin"] == "vgs.voice" for k in ("visible", "waiting") for r in t[k]))'; }
# Voice's cards in vgs.notifications' layer: the core sends Voice's
# message under its manifest name.
voice_setup_cards() { ipc smoke layerItems vgs.notifications NotificationCard app | py_reply 'import json,sys; print(sum(v["app"] == "Voice" for _, _, v in json.load(sys.stdin)))'; }
voice_setup_silence() { notes status | py_reply 'import json,sys; print(str(json.load(sys.stdin)["silence"]).lower())'; }
# The launcher state present, so the press launches: a host without
# xdg-terminal-exec left it missing at the shell's start, and one request
# then answers launcher-missing, launches nothing and probes again, now
# against the stand-in.
capture_terminal_launcher() { ipc shell lent | py_reply 'import json,sys; print(json.load(sys.stdin)["tui"]["launcher"])'; }
capture_terminal_ready() {
  if [[ $(capture_terminal_launcher) == missing ]]; then
    expect "a request before the stand-in's probe answers launcher-missing" "refused: tui=core/doctor reason=launcher-missing" ipc shell openTui core/doctor
  fi
  expect_poll "the launcher state is present for the capture run" present capture_terminal_launcher
}

# Voice's Settings page beside a voxtype daemon the shell did not start,
# one the scene starts as rows/dictation.sh's own daemon stands for one
# the user's session runs: the core's probe finds it answering and reads
# it elsewhere. The daemon then ends with TERM, as the step's
# `systemctl --user disable --now` ends it. A tree whose Voice offers Stop
# the other voxtype runs that step over the stand-in terminal (harness.sh's
# terminal_stand_in), which runs `true` for the script, and is shot once
# the core's daemon, started again on the run's code 0, reads ready; an
# older tree is shot after a bounded wait, still reading elsewhere. The
# model reads installed throughout, so the daemon's is the only Setup
# line; voxtype-audio-bridge stands in beside voxtype, so the enable raises
# no requirement notice. Enablement and stand-ins are put back, the notice
# an enable without them raises closed, and no daemon is left.
voice_elsewhere_pid=""
voice_elsewhere_state() { "${shell_env[@]}" PATH="$shell_start_path" "$shim/voxtype" status --format json | py_reply 'import json,sys; print(json.load(sys.stdin)["alt"])'; }
voice_elsewhere_end() {
  [[ -z $voice_elsewhere_pid ]] || { kill -TERM "$voice_elsewhere_pid" 2>/dev/null || true; wait "$voice_elsewhere_pid" 2>/dev/null || true; }
  voice_elsewhere_pid=""
}
scene_voice-elsewhere() { # MODE
  local voice_scene_failures="$failures"
  local voice_found settings_found stood=() command before stops=false
  tree_has shell/plugins/vgs.voice/manifest.json '"stop-other"' && stops=true
  voice_found="$(plugin_enabled vgs.voice)" || voice_found=unread
  settings_found="$(plugin_enabled vgs.settings)" || settings_found=unread
  [[ $voice_found == True || $voice_found == False ]] || fail "vgs.voice's enablement is unreadable before the Voice elsewhere scene: $voice_found"
  [[ $settings_found == True || $settings_found == False ]] || fail "vgs.settings' enablement is unreadable before the Voice elsewhere scene: $settings_found"
  voice_stand_ins
  voice_bridge_stand_in
  : >"$voice_model_installed"
  # Voice's required commands stand in where the shell finds none, the
  # bridge with voxtype, so enabling it raises no notice of its own.
  for command in wtype wl-copy; do
    [[ $(shell_resolves "$command") == none ]] || continue
    printf '#!/bin/sh\nexit 0\n' >"$shim/$command"
    chmod 755 "$shim/$command"
    stood+=("$command")
  done
  rescan "the Voice elsewhere scene's stand-ins are scanned"
  # Disabling Voice ends the core's daemon, which would refuse the other.
  if [[ $voice_found == True ]]; then
    expect "disabling vgs.voice before the other voxtype starts is allowed" ok ipc shell setPluginEnabled vgs.voice false
    expect_poll "vgs.voice is gone before the other voxtype starts" False record_exists vgs.voice
  fi
  expect_poll "no voxtype daemon answers before the other one starts" stopped voice_elsewhere_state
  "${shell_env[@]}" PATH="$shell_start_path" "$shim/voxtype" daemon >>"$sandbox/voice-elsewhere-daemon.log" 2>&1 &
  voice_elsewhere_pid=$!
  expect_poll "the other voxtype daemon answers" idle voice_elsewhere_state
  if [[ $settings_found == False ]]; then
    expect "enabling vgs.settings for the Voice elsewhere scene is allowed" ok ipc shell setPluginEnabled vgs.settings true
    expect_poll "vgs.settings is built for the Voice elsewhere scene" True record_exists vgs.settings
  fi
  expect "enabling vgs.voice beside the other voxtype is allowed" ok ipc shell setPluginEnabled vgs.voice true
  expect_poll "vgs.voice is built beside the other voxtype" True record_exists vgs.voice
  expect_poll "the core reads the other voxtype's daemon elsewhere" "elsewhere idle" voice_daemon
  voice_setup_page "Voice's page beside another voxtype" "voice-elsewhere-$1-page" "Setup needed"
  [[ $stops == false ]] || expect_poll "Voice offers Stop the other voxtype" stop voice_setup_wanted

  voice_elsewhere_end
  expect_poll "the other voxtype daemon has ended" stopped voice_elsewhere_state
  if [[ $stops == true ]]; then
    voice_setup_key=vgs.voice/stop-other
    terminal_stand_in
    capture_terminal_ready
    before="$(voice_setup_run)" || before=unread
    voice_setup_press "the Stop the other voxtype run"
    expect_poll "the Stop the other voxtype run ends with code 0" 0 voice_setup_code "$before"
    expect_poll "the core's daemon is ready after the Stop the other voxtype run" "ready idle" voice_daemon
    voice_setup_page "Voice's page after the other voxtype stopped" "voice-elsewhere-$1-page-after" "Ready"
  else
    # A tree from before the step: a short bounded wait, 2 s, for a probe
    # it never makes.
    for _ in $(seq 1 10); do [[ $(voice_daemon) == "elsewhere idle" ]] || break; sleep 0.2; done
    voice_setup_page "Voice's page after the other voxtype stopped" "voice-elsewhere-$1-page-after" "Setup needed"
  fi

  # Disabling Voice ends the core's daemon; Voice is enabled again without
  # the stand-ins when the scene found it on.
  expect "disabling vgs.voice after the Voice elsewhere scene is allowed" ok ipc shell setPluginEnabled vgs.voice false
  expect_poll "vgs.voice is gone after the Voice elsewhere scene" False record_exists vgs.voice
  if [[ $settings_found == False ]]; then
    expect "disabling vgs.settings after the Voice elsewhere scene is allowed" ok ipc shell setPluginEnabled vgs.settings false
    expect_poll "vgs.settings is gone after the Voice elsewhere scene" False record_exists vgs.settings
  fi
  expect_poll "no voxtype daemon answers after the Voice elsewhere scene" stopped voice_elsewhere_state
  voice_stand_ins_removed
  rm -f -- "${shim:?}/voxtype-audio-bridge"
  for command in "${stood[@]}"; do rm -f -- "${shim:?}/$command"; done
  rescan "the Voice elsewhere scene's stand-ins are removed"
  if [[ $voice_found == True ]]; then
    expect "enabling vgs.voice again after the Voice elsewhere scene is allowed" ok ipc shell setPluginEnabled vgs.voice true
    expect_poll "vgs.voice is built again after the Voice elsewhere scene" True record_exists vgs.voice
    voice_enable_notice_closed "enabling Voice again without its stand-ins"
  fi
}

# The themes panel summoned over the shipped and catalog packages, the
# light catalog package installed and a refused one: its top, the pointer
# on a row, its catalog scrolled into view, a click on the vgs row held
# behind a gate and the partial result the gate lets through. The stand-in
# runner answers every apply with the exit code and result in
# themes_answer, which change no theme, polls the gate every 50 ms for at
# most 10 s and hands every other command to the real runner. The core
# keeps the last apply result for the shell's life (ThemeRunner.qml), so
# the scene ends on a second click answered with a quiet result, and the
# next pass opens a panel that draws no line under the vgs row. For the
# scene a dark mode's theme file holds the shipped vgs bytes, so its row
# is current and not modified, as the installed light package's is in
# light. The dark and light passes, narrow ones included, must draw the
# same rows, badges and lines at the top and after the failure, Displayed
# aside, which marks the mode's own theme: the first of them sets each
# stage's reference.
themes_mismatch="$home/.config/vgshell/themes/mismatch"
themes_installed=flexoki-light
themes_installed_dir="$home/.config/vgshell/themes/$themes_installed"
themes_gate="$sandbox/shots-themes-gate"
themes_answer="$sandbox/shots-themes-answer"
themes_failed='{"state":"partial","shell":"unchanged","targets":[{"name":"kitty","state":"failed","reason":"placeholder"}],"theme":"vgs","reason":null}'
themes_quiet='{"state":"ok","shell":"unchanged","targets":[],"theme":"vgs","reason":null}'
declare -A themes_panel_reference=() themes_panel_first=()
themes_panel_listed() { ipc smoke readInstance panel vgs.themes catalogEntries | py_reply 'import json,sys; t=sys.stdin.read(); print(t.startswith("[") and len(json.loads(t)) > 0)'; }
themes_panel_shown() {
  local packages
  packages="$(ipc smoke readInstance panel vgs.themes packages)" || return
  [[ $packages != absent ]] && echo open || echo closed
}
themes_panel_last() { ipc smoke readInstance panel vgs.themes last | py_reply 'import json,sys; l=json.load(sys.stdin); print("applying" if l["applying"] else "result" if l["result"] else "none")'; }
# The state of the last apply result the panel draws, or `applying` or
# `none`.
themes_panel_result() { ipc smoke readInstance panel vgs.themes last | py_reply 'import json,sys; l=json.load(sys.stdin); r=l["result"]; print("applying" if l["applying"] else "none" if r is None else r["state"])'; }
# The core's retained list, which the panel copies when it opens: whether
# it accepts the installed light package, and the theme file's package and
# whether it is modified, as `NAME MODIFIED`; and the catalog's install
# flag for that package.
themes_listed_installed() { ipc smoke readInstance service vgs.themes listing | py_reply 'import json,sys; l=json.load(sys.stdin); print(l is not None and any(p["name"] == sys.argv[1] and p["state"] == "ok" for p in l["packages"]))' "$themes_installed"; }
themes_listed_file() { ipc smoke readInstance service vgs.themes listing | py_reply 'import json,sys; l=json.load(sys.stdin); print("none" if l is None else "%s %s" % (l["file"]["name"], json.dumps(l["file"]["modified"])))'; }
themes_catalog_installed() { ipc smoke readInstance service vgs.themes catalog | py_reply 'import json,sys; e=json.load(sys.stdin)["entries"] or []; print(any(x["name"] == sys.argv[1] and x["installed"] for x in e))' "$themes_installed"; }
# The panel's digest: each ThemeRow's visible texts, its name, secondary
# line, badges, action and lines, in tree order, Displayed dropped.
themes_panel_state() { ipc smoke itemTexts panel vgs.themes ThemeRow | py_reply 'import json,sys; print(json.dumps([[t for t in row if t != "Displayed"] for row in json.load(sys.stdin)], ensure_ascii=False))'; }
# `ok` when the rows that draw Displayed are exactly the rows named after
# the published theme, at least one; else the names of the rows that do.
themes_panel_displayed() {
  local name
  name="$(ipc smoke themeName)" || return 1
  ipc smoke itemTexts panel vgs.themes ThemeRow | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if r]
shown = [r[0] for r in rows if "Displayed" in r]
print("ok" if shown and shown == [r[0] for r in rows if r[0] == sys.argv[1]] else "displayed=" + json.dumps(shown))' "$name"
}
# `ok` once the panel lists its catalog, reads the theme file unmodified
# and marks the published theme's rows Displayed; else what it lacks.
themes_panel_settled() {
  local listed file
  listed="$(themes_panel_listed)" || return 1
  [[ $listed == True ]] || { echo "catalog-listed=$listed"; return 0; }
  file="$(ipc smoke readInstance panel vgs.themes file | py_reply 'import json,sys; f=json.load(sys.stdin); print("unmodified" if f is not None and f["modified"] is False else "file=" + json.dumps(f))')" || return 1
  [[ $file == unmodified ]] || { echo "$file"; return 0; }
  themes_panel_displayed
}
# themes_panel_compare MODE STAGE: in a dark or light mode, the first one
# the run takes records STAGE's digest once the panel has settled, and
# every later one must draw that digest.
themes_panel_compare() {
  local base="${1%-narrow}" digest
  [[ $base == dark || $base == light ]] || return 0
  if [[ -z ${themes_panel_first[$2]:-} ]]; then
    expect_poll "the themes panel has settled for its $2 reference ($1)" ok themes_panel_settled
    if digest="$(themes_panel_state)"; then
      themes_panel_reference[$2]="$digest"
      themes_panel_first[$2]="$1"
    else
      fail "the themes panel's $2 rows are unreadable ($1): $digest"
    fi
  else
    expect_poll "the themes panel shows the same rows, badges and messages as the ${themes_panel_first[$2]} pass at its $2 ($1)" "${themes_panel_reference[$2]}" themes_panel_state
    expect "the themes panel marks the published theme's rows Displayed at its $2 ($1)" ok themes_panel_displayed
  fi
}
# themes_answer_write CODE RESULT: the stand-in's answer to the next apply.
themes_answer_write() {
  printf '%s\n%s\n' "$1" "$2" >"$themes_answer.tmp" && mv -T -- "$themes_answer.tmp" "$themes_answer"
}
themes_stand_in() {
  cp -p -- "$repo/bin/vgshell" "$repo/bin/vgshell.real" || return 1
  cat >"$repo/bin/vgshell.next" <<SH || return 1
#!/usr/bin/env bash
if [[ \${1:-} == theme && \${2:-} == apply ]]; then
  for _ in \$(seq 1 200); do [[ -e $(printf %q "$themes_gate") ]] && break; sleep 0.05; done
  { IFS= read -r code && IFS= read -r answer; } <$(printf %q "$themes_answer") || exit 1
  printf '%s\n' "\$answer"
  exit "\$code"
fi
exec $(printf %q "$repo/bin/vgshell.real") "\$@"
SH
  chmod 755 -- "$repo/bin/vgshell.next" && mv -T -- "$repo/bin/vgshell.next" "$repo/bin/vgshell"
}
scene_themes_panel() { # MODE
  local base="${1%-narrow}" name
  mkdir -p -- "$themes_mismatch"
  printf '%s\n' '{ "schemaVersion": 1, "name": "other", "tokens": {} }' >"$themes_mismatch/theme.json"
  rm -rf -- "${themes_installed_dir:?}"
  # The runner's install writes the catalog marker the catalog reads the
  # package installed by.
  sandbox_vgshell theme install "$themes_installed" >/dev/null || fail "$themes_installed installs for the themes panel"
  if [[ $base == dark ]]; then
    { cp -- "$repo/themes/vgs/theme.json" "$theme_file.tmp" && mv -T -- "$theme_file.tmp" "$theme_file"; } || fail "the shipped vgs theme file could not be written for the themes panel"
  fi
  # The service reads its sources for a change only while a browser view
  # is open, so the scene asks it to read the install and the theme file.
  expect "the themes service reads its sources for the themes panel ($1)" ok ipc vgs.themes invoke refresh-browser-data ''
  expect_poll "the theme list accepts the installed $themes_installed for the themes panel ($1)" True themes_listed_installed
  expect_poll "the catalog reads $themes_installed installed for the themes panel ($1)" True themes_catalog_installed
  if [[ $base == dark || $base == light ]]; then
    if name="$(ipc smoke themeName)"; then
      expect_poll "the theme list reads the $name theme file unmodified for the themes panel ($1)" "$name false" themes_listed_file
    else
      fail "the published theme's name is unreadable for the themes panel ($1)"
    fi
  fi
  expect "the unanchored themes panel summons" ok ipc shell summon panel vgs.themes '{}'
  expect_poll "the themes panel lists its catalog" True themes_panel_listed
  ipc smoke scrollTo panel vgs.themes 0 >/dev/null || fail "the themes panel did not scroll to its top for its initial image"
  themes_panel_compare "$1" top
  park_pointer
  take "panels-$1-themes"
  ipc smoke revealText panel vgs.themes NavigationRow vgs >/dev/null || fail "the themes panel did not reveal its vgs row for the hover"
  hover_on "the pointer rests on the themes panel's vgs row" panel vgs.themes NavigationRow vgs && take_posed "panels-$1-themes-catalog"
  park_pointer
  ipc smoke scrollTo panel vgs.themes 100000 >/dev/null || fail "the themes panel did not scroll to its catalog"
  take "panels-$1-themes-catalog-overview"
  ipc smoke scrollTo panel vgs.themes 0 >/dev/null || fail "the themes panel did not scroll to its top"
  rm -f -- "$themes_gate"
  { themes_answer_write 3 "$themes_failed" && themes_stand_in; } || fail "the themes panel's stand-in runner could not be written"
  click_in vgs:panel panel vgs.themes NavigationRow vgs || fail "the click on the themes panel's vgs row failed"
  expect_poll "the themes panel shows the held apply" applying themes_panel_last
  park_pointer
  take "panels-$1-themes-applying"
  touch -- "$themes_gate"
  expect_poll "the themes panel shows the partial result" result themes_panel_last
  themes_panel_compare "$1" failure
  take "panels-$1-themes-failure"
  themes_answer_write 0 "$themes_quiet" || fail "the themes panel's quiet answer could not be written"
  click_in vgs:panel panel vgs.themes NavigationRow vgs || fail "the click that clears the themes panel's result failed"
  expect_poll "the themes panel's last result is the quiet one, which draws no line" ok themes_panel_result
  mv -T -- "$repo/bin/vgshell.real" "$repo/bin/vgshell" || fail "the real runner could not be restored"
  rm -f -- "$themes_gate" "$themes_answer"
  expect "the themes panel hides" ok ipc shell hide panel vgs.themes
  expect_poll "the themes panel is gone" closed themes_panel_shown
  rm -rf -- "${themes_mismatch:?}" "${themes_installed_dir:?}"
  # Later scenes read the run's own theme file again.
  [[ $base != dark ]] || set_mode "$base"
}

# The Dev Tools window: its top, the pointer on an Install button, and one
# shot per page down its list, at most four.
devtools_shown() {
  local box
  box="$(ipc smoke instanceGeometry window vgs.devtools)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
devtools_sections() { ipc smoke itemTexts window vgs.devtools SectionHeader | py_reply 'import json,sys; print(len(json.load(sys.stdin)) > 1)'; }
scene_devtools() { # MODE
  local page=1 y=0 at cy ch h hover=Install
  expect "the Dev Tools window summons" ok ipc vgs.devtools invoke open ''
  expect_poll "the Dev Tools window is shown" shown devtools_shown
  expect_poll "the Dev Tools window draws its sections" True devtools_sections
  expect "the Dev Tools window's root takes the focus for the top image" focused ipc smoke invokeInstance window vgs.devtools focusInstance ""
  take "devtools-$1-top"
  # The VGS row draws Details only where its problem line clips
  # (ToolRow.qml), as in the narrow pass: the sandbox's install method is
  # always unknown, so the line is there whatever the other scenes set up.
  # Where the line fits, the first row's Install takes the hover.
  [[ $(ipc smoke windowGeometry window vgs.devtools RowAction Details) != \[* ]] || hover=Details
  local hover_offset
  hover_offset="$(ipc smoke revealText window vgs.devtools RowAction "$hover")" || hover_offset=unread
  [[ $hover_offset =~ ^[0-9]+([.][0-9]+)?$ ]] || fail "the Dev Tools $hover button was not revealed: $hover_offset"
  hover_on "the pointer rests on the Dev Tools $hover button" window vgs.devtools RowAction "$hover" "window:Dev Tools" && take_posed "devtools-$1-hover"
  park_pointer
  while (( page <= 4 )); do
    at="$(ipc smoke scrollTo window vgs.devtools "$y")" || at=""
    if [[ $at != "["* ]]; then fail "the Dev Tools window did not scroll: ${at:-no reply}"; break; fi
    read -r cy ch h < <(python3 -c 'import json,sys; print(*(int(v) for v in json.loads(sys.argv[1])))' "$at")
    (( page == 1 )) || take "devtools-$1-p$page"
    (( cy + h < ch )) || break
    y=$(( cy + h - 40 )); page=$(( page + 1 ))
  done
  expect "the Dev Tools window hides" ok ipc shell hide window vgs.devtools
  expect_poll "the Dev Tools window is gone" hidden devtools_shown
}

# The System window as it opens with no System section enabled: the
# sidebar holds Shell & Plugins alone and the page its empty state. The
# sandbox starts the plugin disabled, so the scene enables it for the shot
# and disables it again. A tree that ships vgs.displays then takes System
# → Displays, system-<mode>-displays, over the device fakes' Pro Display
# XDR, placed on the output by the pane's own choice, and two Studio
# Displays the helper cannot place; the fakes' system tree keeps the
# core's step probe off the host's /sys and /dev. The arrangement shows two
# monitors: the shot's own output and a second nested Wayland output placed
# as the owner's portrait 5K is, left of and above it, which the scene
# removes after the shot. A headless output stays 0x0 in the sandbox
# (scripts/smoke/mode-hold.sh); a nested Wayland output takes the mode.
# A tree that ships vgs.sound then takes its Sound section,
# system-<mode>-sound, over the sandbox's private PipeWire
# (scripts/smoke/devices.sh), with a test stream that plays in the
# sandbox's environment alone, enabled for the shot and disabled again.
# A tree that ships vgs.mouse then takes its Mouse section,
# system-<mode>-mouse, over Hyprland's nested pointer list, enabled for
# the shot and disabled again, and the same section with Pointer speed
# set over the user's own line, system-<mode>-mouse-overridden: the user
# file sets the speed, so the layer applies the option, and a line after
# the VGS loading line of hyprland.lua sets another, as rows/mouse.sh
# plants it, so the row names that value and offers it. Both
# files go back as the take found them. Displays stays enabled through the
# other Hardware shots, so the sidebar shows the group as a user with
# several sections sees it.
system_shown() {
  local box
  box="$(ipc smoke instanceGeometry window vgs.system)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
displays_output="VGS-PLANTED-VRR"
# The rule of the Displays shot's second monitor: a 5120x2880 panel at
# scale 2, turned to portrait, left of and above the shot's output.
displays_output_rule="hl.monitor({ output = \"$displays_output\", mode = \"5120x2880@60\", position = \"-1440x-620\", scale = 2, transform = 1 })"
# The displays service's reading of the second monitor as WxH@X,Y
# scale=S transform=T, or absent while it lists none.
displays_second_output() { ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; m=[o for o in json.load(sys.stdin) if o["name"]==sys.argv[1]]; print("%dx%d@%d,%d scale=%g transform=%d" % (m[0]["width"], m[0]["height"], m[0]["x"], m[0]["y"], m[0]["scale"], m[0]["transform"]) if m else "absent")' "$displays_output"; }
# displays_output_taken: the Displays shot's second monitor rule applied
# again, then the compositor's reading of that monitor as WxH@X,Y scale=S
# transform=T. A nested Wayland output comes up at the sink's 1920x1080
# and takes a rule's mode only once it exists, as take_mode in
# scripts/smoke/mode-hold.sh applies it, so each poll applies the rule.
displays_output_taken() {
  local reply
  reply="$(hypr eval "$displays_output_rule")" || return
  [[ $reply == ok ]] || { printf 'eval-refused: %s\n' "$reply" >&2; return 1; }
  hypr -j monitors all | py_reply 'import json,sys; m=[o for o in json.load(sys.stdin) if o["name"]==sys.argv[1]]; print("%dx%d@%d,%d scale=%g transform=%d" % (m[0]["width"], m[0]["height"], m[0]["x"], m[0]["y"], m[0]["scale"], m[0]["transform"]) if m else "absent")' "$displays_output"
}
# Adding the scaled output changes HyprlandLayer's highestMonitorScale;
# its asynchronous reload clears eval-only rules (smoke/mode-hold.sh).
# The scene's saved configuration keeps this rule through later reloads.
# Reapply through the bounded poll until Hyprland and the service agree.
# eval emits no monitor event, so a stale service needs another refresh.
displays_outputs_applied() {
  local taken listed reply
  listed="$(displays_second_output)" || return
  taken="$(displays_output_taken)" || return
  if [[ $taken != '5120x2880@-1440,-620 scale=2 transform=1' ]]; then
    printf 'hyprland=[%s] service=[%s]\n' "$taken" "$listed"
  elif [[ $listed != "$taken" ]]; then
    reply="$(hypr output create headless "$displays_output-READ")" || return
    [[ $reply == ok ]] || { printf 'refresh-create-refused: %s\n' "$reply" >&2; return 1; }
    reply="$(hypr output remove "$displays_output-READ")" || return
    [[ $reply == ok ]] || { printf 'refresh-remove-refused: %s\n' "$reply" >&2; return 1; }
    printf 'hyprland=[%s] service=[%s]\n' "$taken" "$listed"
  else
    printf '%s\n' "$taken"
  fi
}
displays_listed() { ipc smoke readInstance service vgs.displays values | py_reply 'import json,sys; print(len(json.load(sys.stdin)["displays"]["items"]))'; }
# How many shown messages of the Mouse section link the user's own value.
mouse_offers() { ipc smoke itemValues window vgs.mouse MouseRow hyprlandWords,messageItem.visible,messageItem.links | py_reply 'import json,sys; print(sum(1 for r in json.load(sys.stdin) if r["messageItem.visible"] and any(l["words"] == r["hyprlandWords"] for l in r["messageItem.links"] or [])))'; }
mouse_speed() { hypr -j getoption input:sensitivity | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v.get("float"), v["set"]]))'; }
take_mouse_overridden() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-mouse-shot.json"
  cp -- "$user" "$saved"
  hypr_lua_save mouse-shot
  python3 - "$user" <<'PY' || fail "the user file took no pointer speed"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.mouse"), None)
if row is None:
    row = {"id": "vgs.mouse"}
    rows.append(row)
row["sensitivity"] = 0.5
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
  expect "the configuration reloads with a pointer speed" ok ipc shell reloadConfig
  expect_poll "the layer's pointer speed reaches Hyprland" '[0.5, true]' mouse_speed
  printf '%s\n' 'hl.config({ input = { sensitivity = -0.5 } })' >>"$home/.config/hypr/hyprland.lua"
  expect "the nested instance reloads with the user's pointer speed" ok hypr reload config-only
  expect_poll "the Pointer speed row offers the user's value" 1 mouse_offers
  park_pointer
  take "system-$1-mouse-overridden"
  hypr_lua_restore mouse-shot || fail "hyprland.lua is put back after the overridden Mouse shot"
  expect "the nested instance reloads without the user's pointer speed" ok hypr reload config-only
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the overridden Mouse shot"
  expect "the configuration reloads as the Mouse shot found it" ok ipc shell reloadConfig
}
scene_wide-settings() { # MODE
  local first_output geometry status=0
  devices_up || status=$?
  if ((status != 0)); then fail "the wide Settings device fakes failed: $devices_state"; return; fi
  devices_system_tree >/dev/null || { fail "the wide Settings system tree failed"; return; }
  devices_audio_play
  for id in vgs.system vgs.displays vgs.mouse vgs.sound vgs.settings vgs.agent-warden; do
    expect "enabling $id for wide Settings is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id is built for wide Settings" True record_exists "$id"
  done
  close_notices
  expect_poll "the wide Settings displays are listed" 3 displays_listed
  first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || return
  expect "wide Settings assigns the XDR" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
  python3 - "$theme_file" <<'PY'
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path))
doc.setdefault("tokens", {}).setdefault("size", {}).setdefault("window", {}).update({"width": 2000, "heightShare": 0.8})
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PY
  expect_poll "the wide Settings window token is published" 2000 ipc smoke themeValue size.window.width
  for id in vgs.displays vgs.mouse vgs.sound; do
    expect "wide Settings opens $id" ok ipc shell summon window vgs.system "{\"pane\":\"$id\"}"
    expect_poll "wide Settings mounts $id" "[\"$id\"]" window_panes
    if [[ $id == vgs.sound ]]; then
      expect_poll "wide Settings Sound lists the test stream" true sound_lists_player
    fi
    expect "wide Settings clears visual focus" focused ipc smoke invokeInstance window vgs.system focusInstance ""
    park_pointer
    take "wide-settings-$1-$id"
    if geometry="$(ipc smoke instanceGeometry window vgs.system)"; then
      record_item "wide-settings-$1-$id" "$geometry"
    else
      fail "the wide Settings window geometry is unreadable for $id"
    fi
    expect "wide Settings closes $id" ok ipc shell hide window vgs.system
    expect_poll "wide Settings is gone after $id" hidden system_shown
  done
  expect "the Settings window opens for wide Agent Warden" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for wide Agent Warden" 1 settings_count
  plugin_page_shots "$1" vgs.agent-warden "wide-settings-$1-vgs.agent-warden" settings
  if geometry="$(ipc smoke instanceGeometry "$settings_kind" vgs.settings)" && [[ $geometry == "["* ]]; then
    printf 'sandbox-shots: wide-settings mode=%s plugin=vgs.agent-warden phase=after-page-walk geometry=%s\n' "$1" "$geometry"
  else
    fail "the wide Agent Warden Settings geometry is unreadable"
  fi
  settings_close
  kill -- "-$devices_player_pid" 2>/dev/null || true
  set_mode "$1"
}

scene_system() { # MODE
  local status=0 tree_state first_output displays_on=false geometry_failures
  expect "enabling vgs.system for its shot is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "the System window summons" ok ipc shell summon window vgs.system '{}'
  expect_poll "the System window is shown" shown system_shown
  expect "the System window's root takes the focus" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  park_pointer
  take "system-$1"
  expect "the System window hides" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone" hidden system_shown
  if ships_plugin vgs.displays; then
    devices_up || status=$?
    if ((status != 0)); then
      fail "the device fakes for the Displays shot did not start: $devices_state"
    elif ! tree_state="$(devices_system_tree)"; then
      fail "the fakes' system tree for the Displays shot: $tree_state"
    else
      expect "enabling vgs.displays for its shot is allowed" ok ipc shell setPluginEnabled vgs.displays true
      expect_poll "the displays service lists the three fake displays" 3 displays_listed
      first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || fail "the outputs the displays service reads are unreadable"
      expect "the pane's choice puts the XDR on the output" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
      hypr_lua_save displays-shot
      printf '%s\n' "$displays_output_rule" >>"$home/.config/hypr/hyprland.lua"
      expect "the nested compositor adds the Displays shot's second monitor" ok hypr output create wayland "$displays_output"
      # The nested Wayland panel has no VRR hardware. Only the shell's
      # systeminfo read gets the planted capability; its output name labels
      # the planted panel in the arrangement canvas.
      cat >"$sandbox/displays-systeminfo" <<EOF
Monitor info:
	Panel $displays_output: 5120x2880, 60 -> backend wayland
		explicit ❌
		edid:
			hdr ❌
			chroma ❌
			bt2020 ❌
		vrr capable ✔️
		non-desktop ❌
State:
EOF
      cat >"$shim/hyprctl.displays-shot" <<EOF
#!/usr/bin/env bash
if [[ \$* == *systeminfo ]]; then cat -- "$sandbox/displays-systeminfo"; else exec "$shim/hyprctl.real" "\$@"; fi
EOF
      chmod 755 "$shim/hyprctl.displays-shot"
      shim_hyprctl displays-shot
      expect "System → Displays summons" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
      expect_poll "System → Displays is shown" '["vgs.displays"]' window_panes
      geometry_failures=$failures
      expect_poll "displays-geometry-not-applied: Hyprland and the displays service agree on the second monitor's rule" "5120x2880@-1440,-620 scale=2 transform=1" displays_outputs_applied
      expect "the displays service lists the second monitor where the rule puts it" "5120x2880@-1440,-620 scale=2 transform=1" displays_second_output
      if ((failures == geometry_failures)); then
        park_pointer
        take "system-$1-displays"
      fi
      shim_hyprctl real
      expect "the System window hides after Displays" ok ipc shell hide window vgs.system
      expect_poll "the System window is gone after Displays" hidden system_shown
      expect "the Displays shot's second monitor is removed" ok hypr output remove "$displays_output"
      expect_poll "the displays service drops the second monitor" absent displays_second_output
      hypr_lua_restore displays-shot || fail "hyprland.lua is put back after the Displays shot"
      expect "the nested instance reloads without the Displays shot's rule" ok hypr reload config-only
      displays_on=true
    fi
  fi
  if ships_plugin vgs.sound; then
    status=0
    devices_up || status=$?
    if ((status != 0)); then
      fail "the device fakes the Sound shot reads did not start: $devices_state"
    else
      devices_audio_play
      expect "enabling vgs.sound for its shot is allowed" ok ipc shell setPluginEnabled vgs.sound true
      expect "the System window summons on the Sound section" ok ipc shell summon window vgs.system '{"pane":"vgs.sound"}'
      expect_poll "the Sound section is mounted" '["vgs.sound"]' window_panes
      expect_poll "the Sound section lists the test stream" true sound_lists_player
      park_pointer
      take "system-$1-sound"
      expect "disabling vgs.sound while its section is shown is allowed" ok ipc shell setPluginEnabled vgs.sound false
      expect_poll "the window names the Sound section that left" '"Sound is no longer enabled."' ipc smoke readInstance window vgs.system notice
      park_pointer
      take "system-$1-sound-disabled"
      expect "the System window hides after the Sound shot" ok ipc shell hide window vgs.system
      expect_poll "the System window is gone after the Sound shot" hidden system_shown
      kill -- "-$devices_player_pid" 2>/dev/null || true
    fi
  fi
  if ships_plugin vgs.mouse; then
    expect "enabling vgs.mouse for its shot is allowed" ok ipc shell setPluginEnabled vgs.mouse true
    expect "System → Mouse summons" ok ipc shell summon window vgs.system '{"pane":"vgs.mouse"}'
    expect_poll "System → Mouse is shown" '["vgs.mouse"]' window_panes
    park_pointer
    take "system-$1-mouse"
    take_mouse_overridden "$1"
    expect "the System window hides after Mouse" ok ipc shell hide window vgs.system
    expect_poll "the System window is gone after Mouse" hidden system_shown
    expect "disabling vgs.mouse after its shot is allowed" ok ipc shell setPluginEnabled vgs.mouse false
  fi
  if ships_plugin vgs.keyboard; then
    local keyboard_saved="$sandbox/shell-before-keyboard-shot.json"
    cp -- "$home/.config/vgshell/shell.json" "$keyboard_saved"
    python3 - "$home/.config/vgshell/shell.json" <<'PYKEYBOARD'
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.keyboard"), None)
if row is None:
    row = {"id": "vgs.keyboard"}
    rows.append(row)
row.update(layouts="us,de", variants=",nodeadkeys")
with open(path + ".tmp", "w") as out: json.dump(doc, out)
os.replace(path + ".tmp", path)
PYKEYBOARD
    expect "the keyboard shot configuration reloads" ok ipc shell reloadConfig
    expect "enabling Keyboard for its shot is allowed" ok ipc shell setPluginEnabled vgs.keyboard true
    expect "placing Keyboard for its shot is allowed" ok ipc shell setPluginPlaced vgs.keyboard true
    expect_poll "the keyboard shot has two layouts" '"us,de"' keyboard_shot_layouts
    expect "System Keyboard summons" ok ipc shell summon window vgs.system '{"pane":"vgs.keyboard"}'
    expect_poll "System Keyboard is mounted" '["vgs.keyboard"]' window_panes
    expect_poll "the Keyboard layout catalog is ready" '"ready"' keyboard_shot_catalog
    park_pointer
    take "system-$1-keyboard"
    keyboard_shot_reveal "Key Repeat"
    park_pointer
    take "system-$1-keyboard-repeat"
    keyboard_shot_reveal "Modifier Options"
    # At the scene's default size the pane fits its view, so the Key Repeat
    # reveal already shows Modifier Options and this reveal moves nothing;
    # the shot opens the section's Modifier keys list, a frame the previous
    # shot never drew.
    if keyboard_shot_modifier_list; then
      expect_poll "the Modifier keys list is open for its shot" true keyboard_shot_modifier_open
      take_posed "system-$1-keyboard-modifiers"
      type_keys -k Escape || fail "closing the Modifier keys list failed"
      expect_poll "the Modifier keys list is closed after its shot" false keyboard_shot_modifier_open
    else
      fail "opening the Modifier keys list failed"
    fi
    expect "System hides after the keyboard pane shot" ok ipc shell hide window vgs.system
    expect_poll "System is gone before the keyboard widget shot" hidden system_shown
    park_pointer
    take "system-$1-keyboard-widget"
    widget_right_click vgs.keyboard || fail "opening the Keyboard widget menu failed"
    expect_poll "the Keyboard widget menu is open for its shot" true ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuOpen
    expect "the widget menu includes Keyboard Controls, System settings, Readme and Settings" '["Hide","Keyboard Controls","Keyboard Settings","Readme","Settings"]' ipc smoke readInstance "$(bar_key)" vgs.keyboard frameMenuEntries
    take "system-$1-keyboard-widget-menu"
    type_keys -k Home -k Down -k Return || fail "opening Keyboard Controls from its widget menu failed"
    expect_poll "the widget action opens the typed Keyboard panel" '[["us", ""], ["de", "nodeadkeys"]]' keyboard_shot_panel_sources
    expect "the panel takes source-list focus" '["DeviceRow","English (US)"]' ipc smoke activeFocusItem panel vgs.keyboard
    type_keys -M shift -k F10 -m shift || fail "opening the Keyboard input source menu failed"
    expect_poll "the source menu opens with the Remove entry" True keyboard_shot_source_menu
    take "system-$1-keyboard-panel-menu"
    type_keys -k Escape || fail "closing the Keyboard input source menu failed"
    expect "Keyboard Controls hides after its shot" ok ipc shell hide panel vgs.keyboard
    expect "disabling Keyboard after its shot is allowed" ok ipc shell setPluginEnabled vgs.keyboard false
    cp -- "$keyboard_saved" "$home/.config/vgshell/shell.json.tmp" && mv -T -- "$home/.config/vgshell/shell.json.tmp" "$home/.config/vgshell/shell.json"
    expect "the keyboard shot configuration restores" ok ipc shell reloadConfig
  fi
  if [[ $displays_on == true ]]; then
    expect "disabling vgs.displays after the System shots is allowed" ok ipc shell setPluginEnabled vgs.displays false
    rm -f -- "${home:?}/.local/state/vgshell/plugins/vgs.displays/assignments.json"
  fi
}
# widget_right_click ID: a right click on the centre of plugin ID's bar
# widget, which opens its menu.
widget_right_click() { # ID
  local box x y
  box="$(ipc smoke instanceGeometry "$(bar_key)" "$1")" || return 1
  [[ $box == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$box") || return 1
  hover "$((x - 1))" "$y" && right_click "$x" "$y"
}
keyboard_shot_modifier_list() {
  local box x y
  box="$(ipc smoke scopedWindowGeometry window vgs.keyboard KeyboardRow "Modifier keys" Select Default)" || return 1
  read -r x y < <(at_centre "window:System Settings" "$box") || return 1
  hover "$((x - 1))" "$y" && click "$x" "$y"
}
keyboard_shot_modifier_open() { ipc smoke readMatchingDescendant window vgs.keyboard Select textRole label listOpen; }
keyboard_shot_panel_sources() { ipc smoke readDescendant panel vgs.keyboard KeyboardControls sources | py_reply 'import json,sys; print(json.dumps([[r["code"], r["variant"]] for r in json.load(sys.stdin)]))'; }
keyboard_shot_source_menu() { ipc smoke menus panel vgs.keyboard | py_reply 'import json,sys; menus=json.load(sys.stdin); print(any(m["opened"] and m["entries"] == ["Move down", "Remove"] for m in menus))'; }
keyboard_shot_reveal() {
  local at
  at="$(ipc smoke revealText window vgs.system SectionHeader "$1")" || { fail "the Keyboard section cannot be revealed"; return 1; }
  [[ $at =~ ^[0-9]+([.][0-9]+)?$ ]] || { fail "the Keyboard section has no scroll position: $at"; return 1; }
}
keyboard_shot_layouts() { hypr -j getoption input:kb_layout | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("str")))'; }
keyboard_shot_catalog() { ipc smoke statusValues vgs.keyboard | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("catalog", {}).get("state", "absent")))'; }
sound_lists_player() { ipc smoke itemTexts window vgs.sound FormRow | py_reply 'import json,sys; print(json.dumps(any("Smoke Player" in t for row in json.load(sys.stdin) for t in row)))'; }

# The System window's Bluetooth section over the device fakes: the
# planted adapter, its connected headphones and a nearby keyboard the
# setup adds. The service holds `system`, so the core's step probes run in
# the fakes' system tree (devices_system_tree), never the host's; a setup
# that could not make that tree, start the fakes or read the shell inside
# the sandbox fails the run and enables nothing.
bluetooth_shot_ready=false
scene_bluetooth() { # MODE
  [[ $bluetooth_shot_ready == true ]] || return 0
  expect "enabling vgs.bluetooth for its shot is allowed" ok ipc shell setPluginEnabled vgs.bluetooth true
  expect "enabling vgs.system for the Bluetooth shot is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "the Bluetooth section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.bluetooth"}'
  expect_poll "the Bluetooth section lists the nearby keyboard" 1 bluetooth_nearby
  park_pointer
  take "bluetooth-$1"
  # The pointer resting on a sidebar row the selection is not on, then on
  # the Nearby list's second row: each list's one hover.
  hover_on "the pointer rests on the System sidebar's Shell & Plugins row" window vgs.system "$footer_row" "Shell & Plugins" "window:System Settings" && take_posed "bluetooth-$1-sidebar-hover"
  park_pointer
  expect "the System window hides" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone" hidden system_shown
  click_centre "$(bar_key)" vgs.bluetooth || fail "the click on the Bluetooth widget failed"
  expect_poll "the Bluetooth widget opens its dropdown" shown bluetooth_shot_panel
  park_pointer
  take "bluetooth-$1-dropdown"
  expect_poll "the dropdown lists the second nearby device" shown bluetooth_panel_row "Travel Mouse"
  hover_on "the pointer rests on the dropdown's Travel Mouse row" panel vgs.bluetooth DeviceRow "Travel Mouse" && take_posed "bluetooth-$1-dropdown-hover"
  park_pointer
  expect "the Bluetooth dropdown hides" ok ipc shell hide panel vgs.bluetooth
  expect_poll "the Bluetooth dropdown is gone" hidden bluetooth_shot_panel
  # The widget's menu, opened by the pointer, the pointer on its Readme
  # entry.
  widget_right_click vgs.bluetooth || fail "opening the Bluetooth widget menu failed"
  expect_poll "the Bluetooth widget menu is open for its shot" true ipc smoke readInstance "$(bar_key)" vgs.bluetooth frameMenuOpen
  if point_item "popup:$(bar_key)" vgs.bluetooth "" "" MenuItem Readme >/dev/null; then
    ok "the pointer rests on the Bluetooth widget menu's Readme entry"
    take_posed "bluetooth-$1-menu-hover"
  else
    fail "the pointer did not rest on the Bluetooth widget menu's Readme entry"
  fi
  type_keys -k Escape || fail "closing the Bluetooth widget menu failed"
  expect_poll "the Bluetooth widget menu is closed" false ipc smoke readInstance "$(bar_key)" vgs.bluetooth frameMenuOpen
  park_pointer
  expect "disabling vgs.bluetooth after its shot is allowed" ok ipc shell setPluginEnabled vgs.bluetooth false
}
# The System window's Printers section over the CUPS stand-ins
# (scripts/smoke/fixtures/devices/cups.py): each state is planted in the
# world and announced with CUPS's notification.
# The service holds `system`, so the setup makes the fakes' system tree
# first, as the Bluetooth setup does.
printers_shot_ready=false
printers_office='{"name": "Office", "uri": "ipp://office.local/ipp/print", "state": "idle", "message": "", "jobs": 0, "accepting": true}'
printers_lab='{"name": "Lab", "uri": "ipp://lab.local/ipp/print", "state": "idle", "message": "", "jobs": 0, "accepting": true}'
printers_office_busy='{"name": "Office", "uri": "ipp://office.local/ipp/print", "state": "printing", "message": "", "jobs": 2, "accepting": true}'
printers_lab_stopped='{"name": "Lab", "uri": "ipp://lab.local/ipp/print", "state": "stopped", "message": "Paper jam", "jobs": 0, "accepting": true}'
printers_copy="$home/.config/vgshell/plugins/vgs.printers"
printers_cups() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else json.dumps(v["cups"]))'; }
printers_watch() { ipc smoke statusValues vgs.printers | py_reply 'import json,sys; v=json.load(sys.stdin).get("printers"); print("unpublished" if v is None else json.dumps(v["watch"]))'; }
printers_count() { ipc smoke readInstance window vgs.printers printers | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
printers_found() { ipc smoke readInstance window vgs.printers foundList | py_reply 'import json,sys; print(len(json.load(sys.stdin)))'; }
printers_state() { ipc smoke readInstance window vgs.printers printers | py_reply 'import json,sys; print(" ".join(p["state"] for p in json.load(sys.stdin)))'; }
# printers_plant LABEL WORLD MEMBER PRINTER: the world's keys of WORLD set,
# then CUPS's notification MEMBER for PRINTER.
printers_plant() {
  expect "$1: the world changes" world=set cups_world "$2"
  expect "$1: CUPS notifies it" signal=sent cups_signal "$3" "$4"
}
scene_printers() { # MODE
  [[ $printers_shot_ready == true ]] || return 0
  expect "the printers world starts empty" world=set cups_world '{"down": false, "printers": [], "default": "", "devices": [], "refuse": false, "quiet": false}'
  rescan "a scan reads the printer helper on the sandbox's bus for the Printers shots"
  expect "enabling vgs.system for the Printers shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "enabling vgs.printers for its shots is allowed" ok ipc shell setPluginEnabled vgs.printers true
  expect "the Printers section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.printers"}'
  expect_poll "the Printers section lists no printer" 0 printers_count
  expect_poll "the Printers watcher is ready for CUPS's notifications" '"ready"' printers_watch
  park_pointer
  take "printers-$1-empty"
  printers_plant "one printer" "{\"printers\": [$printers_office]}" PrinterAdded Office
  expect_poll "the Printers section lists one printer" 1 printers_count
  take "printers-$1-one"
  printers_plant "two printers" "{\"printers\": [$printers_office, $printers_lab], \"default\": \"Lab\"}" PrinterAdded Lab
  expect_poll "the Printers section lists two printers" 2 printers_count
  take "printers-$1-two"
  printers_plant "a busy printer" "{\"printers\": [$printers_office_busy, $printers_lab]}" JobCreated Office
  expect_poll "Office reads busy" "idle printing" printers_state
  take "printers-$1-busy"
  printers_plant "a stopped printer" "{\"printers\": [$printers_office, $printers_lab_stopped]}" PrinterStateChanged Lab
  expect_poll "Lab reads stopped" "stopped idle" printers_state
  take "printers-$1-error"
  printers_plant "printers ready again" "{\"printers\": [$printers_office, $printers_lab], \"devices\": [{\"class\": \"network\", \"info\": \"Hall Printer\", \"make\": \"HP LaserJet\", \"uri\": \"ipp://hall.local:631/ipp/print\"}, {\"class\": \"direct\", \"info\": \"Brother HL-L2350DW\", \"make\": \"Brother HL-L2350DW\", \"uri\": \"usb://Brother/HL-L2350DW?serial=E7\"}]}" PrinterStateChanged Lab
  expect "Find printers answers ok" ok ipc smoke invokeInstanceArgs window vgs.printers find '{"args": []}'
  expect_poll "the Printers section lists the found devices" 2 printers_found
  expect "an address of another scheme is refused" "refused: address=scheme" ipc smoke invokeInstanceArgs window vgs.printers addAddress '{"args": ["lpd://hall.local/queue"]}'
  take "printers-$1-add"
  expect "the System window hides after the Printers shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Printers shots" hidden system_shown
  expect "disabling vgs.printers after its shots is allowed" ok ipc shell setPluginEnabled vgs.printers false
  # Printing not installed: the copy whose lpstat no PATH holds.
  rm -rf -- "${printers_copy:?}"
  expect "the not-installed Printers copy is written" copy=written cups_uninstalled_copy "$printers_copy"
  rescan "a scan reads the not-installed Printers copy"
  expect "enabling the not-installed Printers copy is allowed" ok ipc shell setPluginEnabled vgs.printers true
  expect "the not-installed Printers section summons" ok ipc shell summon window vgs.system '{"pane":"vgs.printers"}'
  expect_poll "the not-installed Printers section reads printing not installed" '"missing"' printers_cups
  park_pointer
  take "printers-$1-uninstalled"
  expect "the System window hides after the not-installed shot" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the not-installed shot" hidden system_shown
  expect "disabling the not-installed Printers copy is allowed" ok ipc shell setPluginEnabled vgs.printers false
  rm -rf -- "${printers_copy:?}"
  rescan "a scan drops the not-installed Printers copy"
  expect "the printers world is empty again" world=set cups_world '{"printers": [], "default": "", "devices": []}'
}
bluetooth_shot_panel() {
  local box
  box="$(ipc smoke instanceGeometry panel vgs.bluetooth)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
# The rows the section's Nearby list draws for the keyboard the setup adds.
bluetooth_panel_row() {
  local box
  box="$(ipc smoke itemGeometry panel vgs.bluetooth DeviceRow "$1")" || return
  [[ $box == \[* ]] && echo shown || echo absent
}
bluetooth_nearby() { ipc smoke itemTexts window vgs.bluetooth Section | py_reply 'import json,sys; print(sum(t.count("Desk Keyboard") for t in json.load(sys.stdin) if t[:1] == ["Nearby"]))'; }

scene_power() { # MODE
  devices_ready power-shot || return 0
  power_logind_start || return
  printf 'yes\n' >"$power_sleep_replies/CanHibernate"
  printf 'yes\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  devices_usb_wake disabled
  power_start_mocks shots-power balanced
  tree_rescan "the Power shots' fake daemon is scanned"
  power_charge_add_hid
  expect "the power shot starts with a discharging battery object" "/org/freedesktop/UPower/devices/mock_BAT0" power_add_battery 64.0 7200
  power_charge_setup
  power_discharging 64.0 7200
  expect "Power enables for its shot" ok ipc shell setPluginEnabled vgs.power true
  expect "Power's requirement notice is absent" null notice_shown
  expect "Power's widget is placed for its shot" ok ipc shell setPluginPlaced vgs.power true
  expect_poll "Power's service reads the fake battery" 64 power_shot_level
  park_pointer
  take "power-$1-bar"
  click_centre "$(bar_key)" vgs.power || fail "opening Power from its widget failed"
  expect_poll "Power opens its panel" shown power_shot_panel
  park_pointer
  take "power-$1-panel"
  power_shot_charge_limits "$1"
  expect "Power's panel hides" ok ipc shell hide panel vgs.power
  # A tree that ships Stay awake takes it on, for 2 hours, in the bar and
  # the flyout.
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then
    expect "Stay awake starts for its shot" ok ipc vgs.power invoke stay-awake 120
    expect_poll "Power publishes Stay awake on" True power_shot_stay_awake
    park_pointer
    take "power-$1-bar-stay-awake"
    click_centre "$(bar_key)" vgs.power || fail "opening Power with Stay awake on failed"
    expect_poll "Power opens its panel with Stay awake on" shown power_shot_panel
    park_pointer
    take "power-$1-panel-stay-awake"
    expect "Power's Stay awake panel hides" ok ipc shell hide panel vgs.power
    expect "Stay awake ends for its shot" ok ipc vgs.power invoke stay-awake end
    expect_poll "Power publishes Stay awake off" False power_shot_stay_awake
  fi
  if [[ -f $tree/shell/plugins/vgs.power/Pane.qml ]]; then power_shot_pane "$1"; else power_shot_pages "$1" ""; fi
  notes_on "Power notice shots"
  power_discharging 19.0 1800
  expect_poll "Power sends its low battery notice" 1 notes_on_screen
  take "power-$1-notice-low"
  notes_clear "Power low notice shot"
  power_discharging 9.0 600
  expect_poll "Power sends its critical battery notice" 1 notes_on_screen
  take "power-$1-notice-critical"
  notes_off "Power notice shots"
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <false>}"
  power_no_battery
  expect_poll "Power's service reads no battery" False power_shot_battery
  click_centre "$(bar_key)" vgs.power || fail "opening Power with no battery failed"
  expect_poll "Power opens its panel with no battery" shown power_shot_panel
  if [[ $power_shot_charge_api == true ]]; then
    expect_poll "the no-battery charge-limit shot reads no supported system battery" '[false, false, 0, false, false]' power_charge_state
    expect_poll "the no-battery shot hides the charge switch" hidden power_charge_field
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-no-battery"
  expect "Power's panel with no battery hides" ok ipc shell hide panel vgs.power
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then
    expect "Stay awake starts with no battery for its shot" ok ipc vgs.power invoke stay-awake 0
    expect_poll "Power publishes Stay awake on with no battery" True power_shot_stay_awake
    park_pointer
    take "power-$1-bar-no-battery-stay-awake"
    click_centre "$(bar_key)" vgs.power || fail "opening Power with no battery and Stay awake on failed"
    expect_poll "Power opens its panel with no battery and Stay awake on" shown power_shot_panel
    park_pointer
    take "power-$1-panel-no-battery-stay-awake"
    expect "Power's no-battery Stay awake panel hides" ok ipc shell hide panel vgs.power
    expect "Stay awake ends with no battery" ok ipc vgs.power invoke stay-awake end
    expect_poll "Power publishes Stay awake off with no battery" False power_shot_stay_awake
  fi
  power_charge_mock_set "$power_charge_battery" "{'IsPresent': <true>}"
  power_discharging 64.0 7200
  expect_poll "Power's service reads the battery again" 64 power_shot_level
  expect "Power's widget is unplaced after its shot" ok ipc shell setPluginPlaced vgs.power false
  expect "Power disables after its shot" ok ipc shell setPluginEnabled vgs.power false
  power_stop_mocks
  power_logind_stop
  devices_usb_wake remove
}
power_shot_charge_limits() { # MODE: the same open flyout and battery on both revisions
  power_shot_charge_api=false
  if grep -qF 'handle("charge-limit"' "$tree/shell/plugins/vgs.power/Service.qml"; then
    power_shot_charge_api=true
    expect_poll "the charge-limit shot reads the supported system battery off" '[true, false, 80, false, false]' power_charge_state
    expect_poll "the charge-limit shot draws its switch off" off power_charge_field
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-charge-limit-off"
  if [[ $power_shot_charge_api == true ]]; then
    expect "the charge-limit shot asks UPower to turn the limit on" ok ipc vgs.power invoke charge-limit on
    expect_poll "the charge-limit shot reads the system's enabled value" '[true, true, 80, false, false]' power_charge_state
    expect_poll "the charge-limit shot draws its switch on" on power_charge_field
  else
    power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdEnabled': <true>}"
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-charge-limit-on"
  if [[ $power_shot_charge_api == true ]]; then
    power_charge_mock_mode "$power_charge_battery" refuse
    expected_errors+=('power: charge limit write exit=1$')
    expect "the charge-limit refusal shot starts its refused write" ok ipc vgs.power invoke charge-limit off
    expect_poll "the charge-limit refusal shot retains UPower's enabled value" '[true, true, 80, false, true]' power_charge_state
    expect_poll "the charge-limit refusal shot draws one problem line" shown power_charge_error
    park_pointer
    power_shot_charge_take "power-$1-panel-charge-limit-refused"
    power_charge_mock_mode "$power_charge_battery" apply
    expect "the charge-limit shot clears its refusal" ok ipc vgs.power invoke charge-limit off
    expect_poll "the charge-limit shot clears the problem after readback" '[true, false, 80, false, false]' power_charge_state
  else
    power_shot_charge_take "power-$1-panel-charge-limit-refused"
    power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdEnabled': <false>}"
  fi
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdSupported': <false>}"
  if [[ $power_shot_charge_api == true ]]; then
    expect_poll "the unsupported charge-limit shot reads no supported system battery" '[false, false, 0, false, false]' power_charge_state
    expect_poll "the unsupported charge-limit shot hides its switch" hidden power_charge_field
  fi
  park_pointer
  power_shot_charge_take "power-$1-panel-charge-limit-unsupported"
  power_charge_mock_set "$power_charge_battery" "{'ChargeThresholdSupported': <true>}"
  if [[ $power_shot_charge_api == true ]]; then
    expect_poll "the charge-limit shots restore the supported battery off" '[true, false, 80, false, false]' power_charge_state
  fi
}
power_shot_charge_take() { # NAME: record the real flyout for the shared item crop
  local box
  box="$(ipc smoke instanceGeometry panel vgs.power)" || return
  record_item "$1" "$box"
  # The off shot repeats the panel shot above. A tree without this API
  # also draws identical charge-state frames; each still settles two
  # new grim captures and checks clean chrome through take/shot.
  if [[ $1 == power-*-panel-charge-limit-off || ( $power_shot_charge_api == false && $1 == power-*-panel-charge-limit-* ) ]]; then
    shot_last_hash="" take "$1"
  else
    take "$1"
  fi
}
# Power's Settings window page while it is on, power-<mode>-page-<tab>SUFFIX
# for its Settings, Setup and Details tabs, every screen of each, where the
# tree's Settings is a window. A tree that ships Power's section takes them
# in power_shot_pane, while System is on and the page offers it.
power_shot_pages() { # MODE SUFFIX
  local tab
  [[ $manager_scene == settings ]] || return 0
  expect "the Settings window opens for Power's page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Power's page" 1 settings_count
  for tab in settings setup details; do plugin_page_shots "$1" vgs.power "power-$1-page-$tab$2" "$tab"; done
  settings_close
}
# Power's section in System Settings over two idle stage owner fixtures at
# the shipped owners' default times: power-<mode>-pane with the battery and
# the profiles service, power-<mode>-pane-warning with the lock set below
# the screensaver, and power-<mode>-pane-no-profiles once a scan misses the
# profiles service, which offers its install, then Power's page in that
# state; the profiles mock then starts again, for Power's page with it and
# the scene's later shots. The NetworkManager mock's wired devices stand
# for the whole section, so a tree that ships Wake on LAN draws it, and
# power-<mode>-pane-wake shows its switch scrolled into view and hovered;
# power-<mode>-pane-wake-error shows it after a click on its switch whose
# write the nmcli stand-in refuses, over a stand-in list of one wired
# connection, and a second click, whose write the stand-in takes, turns it
# off and clears the error.
# NAME at the section's top, then steps of the measured view height minus
# 40 px, clamped to its end: NAME-middle, NAME-middle-2, ... and NAME-end.
# "Wake sources" selects the view, not a frame. Each frame overlaps the one
# before by at least 40 px, as page shots do, so the set shows every row.
power_shot_pane_pages() { # NAME
  local name="$1" from=0 reach to middle=0 frame first=(FormRow Dim)
  # The System window has separate navigation and content scroll areas.
  # Revealing a content field selects the latter without a new probe API.
  # The section's first field is Stay awake's where the tree ships it.
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then first=(Field Duration); fi
  ipc smoke revealText window vgs.system "${first[@]}" >/dev/null || { fail "Power's section did not reveal its first field"; return; }
  expect_poll "Power's section is at its top" True power_shot_pane_coverage top 0
  take "$name"
  while :; do
    reach="$(power_shot_pane_coverage reach "$from")" || reach=""
    case $reach in True|False) ;; *) fail "Power's section scroll is unreadable: ${reach:-no reply}"; return ;; esac
    to="$(power_shot_pane_coverage step "$from")" || to=""
    power_revealed "$to" || { fail "Power's section scroll step is unreadable: ${to:-no reply}"; return; }
    to="$(ipc smoke setViewY window vgs.system "Wake sources" "$to")" || to=""
    power_revealed "$to" || { fail "Power's section did not scroll to its next frame: ${to:-no reply}"; return; }
    if [[ $reach == True ]]; then
      expect_poll "Power's end shot reaches the section's end and overlaps the shot before" True power_shot_pane_coverage end "$from"
      take "$name-end"
      break
    fi
    expect_poll "Power's frame below overlaps the shot before" True power_shot_pane_coverage next "$from"
    middle=$((middle + 1))
    frame="$name-middle"
    if ((middle > 1)); then frame+="-$middle"; fi
    take "$frame"
    from="$to"
  done
  ipc smoke revealText window vgs.system "${first[@]}" >/dev/null || fail "Power's section did not return to its top"
}

# Whether the section's scroll is at its top; whether a frame at its end
# would overlap the frame at FROM (reach); whether the frame below FROM
# overlaps it (next); or whether it is at its end and overlaps the frame at
# FROM (end). The next position (step) uses the measured view's scroll and
# height, clamped to its end.
power_shot_pane_coverage() { # top|reach|next|end|step FROM
  ipc smoke viewHolding window vgs.system "Wake sources" | py_reply 'import json,sys
d=json.load(sys.stdin)
if not isinstance(d,dict) or not all(k in d for k in ("contentY","contentHeight","height")):
    print("unreadable")
else:
    y,ch,h=(float(d[k]) for k in ("contentY","contentHeight","height"))
    kind,at=sys.argv[1],float(sys.argv[2])
    print({"top": y==0, "reach": ch-h<=at+h-40, "next": at<y<=at+h-40, "end": y+h+1>=ch and y<=at+h-40,
           "step": min(y+h-40,max(0,ch-h))}[kind])' "$1" "$2"
}

power_shot_display_wake() { # MODE
  local mode="$1" key pointer key_state pointer_state state
  power_display_wake_begin || { fail "Power's display wake shot fixture could not start"; return; }
  while read -r key pointer key_state pointer_state state; do
    expect "the display wake $state shot loads later user values" ok power_display_wake_set "$key" "$pointer"
    expect_poll "the display wake $state shot has effective values" "[$key, $pointer]" power_display_wake_effective
    expect_poll "Power draws the effective $state prerequisites" "[\"$key_state\", \"$pointer_state\"]" power_display_wake_read
    power_revealed "$(ipc smoke revealText window vgs.system ValueSourceRow "Key press wake")" || fail "Power's display wake prerequisites were not revealed"
    park_pointer
    take "power-$mode-pane-display-wake-$state"
  done <<'DISPLAY_WAKE_SHOTS'
true true enabled enabled enabled
false false disabled disabled disabled
true false enabled disabled mixed
DISPLAY_WAKE_SHOTS
  power_display_wake_transport unreadable || fail "Power's unreadable display wake shot could not start"
  expect "the display wake unreadable shot reloads with the options refusal" ok hypr reload config-only
  expect_poll "Power draws unreadable prerequisites after the refused read" '["unreadable", "unreadable"]' power_display_wake_read
  power_revealed "$(ipc smoke revealText window vgs.system ValueSourceRow "Key press wake")" || fail "Power's unreadable display wake prerequisites were not revealed"
  park_pointer
  take "power-$mode-pane-display-wake-unreadable"
  expect "the display wake shots restore the private compositor configuration" ok power_display_wake_end
  power_revealed "$(ipc smoke revealText window vgs.system FormRow Dim)" || fail "Power's section did not return to its top after the prerequisite shots"
}

power_shot_pane() { # MODE
  local plugins="$home/.config/vgshell/plugins" wake
  power_stage_owners "$plugins"
  expect "Power's section has two wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" wired
  tree_rescan "the idle stage owner fixtures are scanned"
  expect "the dim owner fixture enables for the Power section shots" ok ipc shell setPluginEnabled acme.power-dim true
  expect "the away owner fixture enables for the Power section shots" ok ipc shell setPluginEnabled acme.power-away true
  expect "enabling vgs.system for Power's section is allowed" ok ipc shell setPluginEnabled vgs.system true
  expect "the System window summons on Power's section" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "Power's section is mounted" '["vgs.power"]' window_panes
  expect_poll "Power's section draws every timeline row and no warning" "complete 0" power_shot_timeline
  wake=no
  grep -q '"wakeOnLan"' "$tree/shell/plugins/vgs.power/manifest.json" && wake=yes
  [[ $wake == no ]] || expect_poll "Power's section draws Wake on LAN off" off power_wol_field
  park_pointer
  power_shot_pane_pages "power-$1-pane"
  if [[ -f $tree/shell/plugins/vgs.power/StayAwake.qml ]]; then
    expect "Stay awake starts for the section shot" ok ipc vgs.power invoke stay-awake 120
    expect_poll "Power publishes Stay awake on for the section" True power_shot_stay_awake
    power_revealed "$(ipc smoke revealText window vgs.system Field "Time left")" || fail "Power's section did not reveal Stay awake"
    park_pointer
    take "power-$1-pane-stay-awake"
    expect "Stay awake ends for the section shot" ok ipc vgs.power invoke stay-awake end
    expect_poll "Power publishes Stay awake off for the section" False power_shot_stay_awake
    power_revealed "$(ipc smoke revealText window vgs.system FormRow Dim)" || fail "Power's section did not return to its timeline"
  fi
  if grep -qF displayWake "$tree/shell/plugins/vgs.power/Pane.qml"; then power_shot_display_wake "$1"; fi
  if [[ $wake == yes ]]; then
    power_revealed "$(ipc smoke revealScopedText window vgs.system Field "Wake on LAN" Switch "")" || fail "the System page does not scroll to Wake on LAN"
    # Both reveals can clamp to the pane end. Capture the switch's hover
    # state so this planned view differs from that resting bottom frame.
    if point_item "scoped:System Settings" window vgs.power Field "Wake on LAN" Switch "" >/dev/null; then
      take_posed "power-$1-pane-wake"
    else
      fail "the pointer did not reach Wake on LAN's switch"
    fi
    park_pointer
    device_reply nmcli 0 'shot-wired:802-3-ethernet' -t -f UUID,TYPE connection show
    device_reply nmcli 0 default -g 802-3-ethernet.wake-on-lan connection show shot-wired
    device_reply nmcli 4 "" connection modify shot-wired 802-3-ethernet.wake-on-lan magic
    device_reply nmcli 0 "" connection modify shot-wired 802-3-ethernet.wake-on-lan none
    click_scoped_in "window:System Settings" window vgs.power Field "Wake on LAN" Switch "" || fail "the click on Wake on LAN's switch failed"
    expect_poll "Wake on LAN shows the refused write" error power_wol_error
    park_pointer
    take "power-$1-pane-wake-error"
    click_scoped_in "window:System Settings" window vgs.power Field "Wake on LAN" Switch "" || fail "the second click on Wake on LAN's switch failed"
    expect_poll "Wake on LAN's error clears after a write the stand-in takes" clear power_wol_error
    power_revealed "$(ipc smoke revealText window vgs.system FormRow Dim)" || fail "the System page does not scroll back to the timeline"
  fi
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter 120
  expect_poll "Power's section warns on the lock row" "complete 1" power_shot_timeline
  park_pointer
  power_shot_pane_pages "power-$1-pane-warning"
  power_stage_setting "$home/.config/vgshell/shell.json" lockAfter null
  expect_poll "Power's section has no warning again" "complete 0" power_shot_timeline
  power_stop_mock "$power_profiles_pid"
  power_profiles_pid=""
  expect_poll "the stopped profiles mock leaves the bus" false power_bus_has org.freedesktop.UPower.PowerProfiles
  tree_rescan "a scan misses the stopped profiles service"
  expect_poll "Power's section offers the profiles service's install" shown power_shot_install
  park_pointer
  power_shot_pane_pages "power-$1-pane-no-profiles"
  expect "the System window hides after Power's section" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after Power's section" hidden system_shown
  power_shot_pages "$1" -no-profiles
  power_start_profiles shots-power-again balanced
  tree_rescan "a scan finds the profiles service again"
  expect_poll "Power's service reads the profiles service again" True power_shot_profiles
  power_shot_pages "$1" ""
  expect "Settings opens for the saved sleep choice" ok ipc shell summon window vgs.settings '{"plugin":"vgs.power","tab":"Settings"}'
  expect "the shot saves a supported Hibernate choice" ok ipc smoke invokeInstanceArgs window vgs.settings writeSetting '{"args":["vgs.power","sleepAction","hibernate"]}'
  printf 'no\n' >"$power_sleep_replies/CanHibernate"
  printf 'no\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  expect "the shot refreshes the lost hibernation capabilities" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","sleepActions"]}'
  expect_poll "Settings preserves the unavailable saved sleep choice" '"Sleep action (unavailable)"' ipc smoke readMatchingDescendant window vgs.settings Select currentText "Sleep action (unavailable)" currentText
  power_revealed "$(ipc smoke revealScopedText window vgs.settings Field "Sleep action" Select "Sleep action (unavailable)")" || fail "Settings does not reveal its sleep repair"
  park_pointer
  take "power-$1-page-sleep-unavailable"
  expect "Power's pane opens for the saved sleep choice" ok ipc shell summon window vgs.system '{"pane":"vgs.power"}'
  expect_poll "the pane preserves the unavailable saved sleep choice" '"Sleep action (unavailable)"' ipc smoke readMatchingDescendant window vgs.power Select currentText "Sleep action (unavailable)" currentText
  power_revealed "$(ipc smoke revealScopedText window vgs.system Field "Sleep action" Select "Sleep action (unavailable)")" || fail "the pane does not reveal its sleep repair"
  park_pointer
  take "power-$1-pane-sleep-unavailable"
  expect "the pane hides after the saved sleep choice shot" ok ipc shell hide window vgs.system
  expect "the shot explicitly restores its supported sleep choice" ok ipc smoke invokeInstanceArgs window vgs.settings writeSetting '{"args":["vgs.power","sleepAction","suspend"]}'
  printf 'yes\n' >"$power_sleep_replies/CanHibernate"
  printf 'yes\n' >"$power_sleep_replies/CanSuspendThenHibernate"
  expect "the shot refreshes its restored sleep capabilities" ok ipc smoke invokeInstanceArgs window vgs.settings refreshChoices '{"args":["vgs.power","sleepActions"]}'
  settings_close
  expect "Power's section's wired fake devices go" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" unwired
  expect "the dim owner fixture disables" ok ipc shell setPluginEnabled acme.power-dim false
  expect "the away owner fixture disables" ok ipc shell setPluginEnabled acme.power-away false
  rm -rf -- "${plugins:?}/acme.power-dim" "${plugins:?}/acme.power-away"
  tree_rescan "a scan drops the idle stage owner fixtures"
}
# The timeline rows Power's section draws and how many of them warn.
# A stage the pane edits in place, the lock in a tree with the shared
# Lock after editor, draws an IdleTimeField in place of its link.
power_shot_timeline() {
  local stages editors
  stages="$(ipc smoke readInstance window vgs.power stages)" || return
  editors="$(ipc smoke itemValues window vgs.power IdleTimeField warning)" || return
  ipc smoke itemValues window vgs.power LinkText text,parent.parent.warning | py_reply 'import json,sys
rows = [r for r in json.load(sys.stdin) if "](page:" in r["text"]]
editors = json.loads(sys.argv[2])
stages = json.loads(sys.argv[1])
print("complete" if stages and len(rows) + len(editors) == len(stages) else "incomplete", sum(r["parent.parent.warning"] != "" for r in rows) + sum(e["warning"] != "" for e in editors))' "$stages" "$editors"
}
power_shot_install() {
  local box
  box="$(ipc smoke windowGeometry window vgs.power RowAction "Install power profiles")" || return
  [[ $box == \[* ]] && echo shown || echo hidden
}
power_shot_panel() {
  local box
  box="$(ipc smoke instanceGeometry panel vgs.power)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
power_shot_level() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"]["battery"]["level"])'; }
power_shot_stay_awake() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"].get("stayAwake", {}).get("active"))'; }
power_shot_profiles() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"]["profile"]["available"])'; }
power_shot_battery() { ipc smoke statusValues vgs.power | py_reply 'import json,sys; print(json.load(sys.stdin)["power"]["battery"]["present"])'; }

# The core's requirement notice, raised by enabling the acme.needs
# fixture, which misses a command it needs; Escape closes it, and the
# fixture is disabled again so the next mode raises it anew.
notice_plugin() { notice_shown | py_reply 'import json,sys; s=json.load(sys.stdin); print(json.dumps(s[0] if s else None))'; }
notice_drawn_key() { ipc smoke noticeDrawn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)[sys.argv[1]]))' "$1"; }
notice_message_hold() { ipc smoke noticeDrawn | py_reply 'import json,sys; print(str(sys.argv[1] in json.load(sys.stdin)["message"]).lower())' "$1"; }
notice_rows_hold() { ipc smoke noticeDrawn | py_reply 'import json,sys; print(str(any(sys.argv[1] in row for row in json.load(sys.stdin)["rows"])).lower())' "$1"; }
shot_reset_ask() { "${shell_env[@]}" "$tree/bin/vgshell" reset </dev/null; }
# notice_moved_from PLUGIN: `closed` once the shown notice is no longer
# PLUGIN's, JSON-quoted as notice_plugin prints it.
notice_moved_from() { local now; now="$(notice_plugin)" || return 1; if [[ $now != "$1" ]]; then echo closed; else echo "$now"; fi; }
# close_notices: every requirement notice the scene's enabling raised
# closed in queue order. The published queue supplies the count. The notices show one at a
# time; Escape closes the shown one once its layer maps and its dialog
# holds the keyboard, and the next then shows.
close_notices() {
  local shown count i
  count="$(ipc shell lent | py_reply 'import json,sys; n=json.load(sys.stdin)["notices"]; print(len(n["waiting"])+(n["shown"] is not None))')" || { fail "the requirement notice queue is unreadable"; return; }
  [[ $count =~ ^[0-9]+$ ]] || { fail "the requirement notice count is $count"; return; }
  for ((i=0; i<count; i++)); do
    shown="$(notice_plugin)" || shown=unread
    [[ $shown == null ]] && break
    expect_poll "the requirement notice of $shown maps" 1 layer_count vgs:notice
    expect_poll "the requirement notice of $shown holds the keyboard" true ipc smoke noticeFocused
    type_keys -k Escape || fail "sending Escape to the requirement notice of $shown failed"
    expect_poll "Escape closes the requirement notice of $shown" closed notice_moved_from "$shown"
  done
  expect_poll "Escape closed every requirement notice" null notice_shown
  expect_poll "the requirement notice layer is gone" 0 layer_count vgs:notice
}
# Initial focus and the title block on a Settings dialog, an anchored
# Network panel and the join form. Posed shots preserve the keyboard ring
# before and after Tab, including when --rev reads the old focus policy.
scene_focus-open() { # MODE
  expect "Settings opens for the title and focus comparison" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for the comparison" 1 settings_count
  expect "the comparison opens its fixture page" ok ipc smoke invokeInstance "$settings_kind" vgs.settings openPlugin acme.probe
  expect_poll "the comparison fixture page is shown" '"acme.probe"' settings_page
  local edit_box
  edit_box="$(ipc smoke invokeInstance "$settings_kind" vgs.settings holdField '{"id":"acme.probe","key":"gap","text":"12"}')" || edit_box="unread"
  [[ $edit_box == \[* ]] || fail "the comparison Gap field took no edit: $edit_box"
  expect "Back raises the comparison dialog" "refused: unsaved=acme.probe" ipc smoke invokeInstance "$settings_kind" vgs.settings back ''
  expect_poll "the comparison dialog is shown" True focus_open_settings_dialog
  park_pointer
  take_posed "focus-open-$1-settings-dialog-opened"
  type_keys -k Tab || fail "Tab in the Settings comparison dialog failed"
  park_pointer
  take_posed "focus-open-$1-settings-dialog-tab"
  ipc smoke invokeInstance "$settings_kind" vgs.settings answer discard >/dev/null || fail "the comparison dialog could not discard its synthetic edit"
  settings_close

  devices_ready focus-open-shot || return 0
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "the comparison prepares fake Wi-Fi" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" prepare
  expect "Network enables for the comparison" ok ipc shell setPluginEnabled vgs.network true
  expect "Network refreshes its comparison replies" ok ipc vgs.network invoke refresh ''
  expect_poll "Network has comparison permission" '"allowed"' ipc smoke readInstance service vgs.network access
  expect_poll "Network has its comparison service" '"running"' ipc smoke readInstance service vgs.network serviceState
  expect "System enables for the comparison" ok ipc shell setPluginEnabled vgs.system true
  expect "Network is placed for the anchored comparison" ok ipc shell setPluginPlaced vgs.network true
  expect_poll "the network widget is built for the comparison" True record_exists vgs.network
  click_centre "$(bar_key)" vgs.network || fail "the comparison network widget did not open its panel"
  expect_poll "the comparison network panel is shown" shown network_shot_panel
  park_pointer
  take_posed "focus-open-$1-network-panel-opened"
  type_keys -k Tab || fail "Tab in the network comparison panel failed"
  park_pointer
  take_posed "focus-open-$1-network-panel-tab"
  expect "the comparison network panel closes" ok ipc shell hide panel vgs.network

  expect "the comparison opens Network in System" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect_poll "the comparison Network pane mounts" shown network_shot_shown
  expect_poll "the comparison Network pane reads the saved mock" '[["VGS Smoke Wi-Fi", "Wpa2Psk", true]]' network_shot_names
  expect "the comparison reveals Other Network" scrolled network_shot_other_reveal
  click_in 'window:System Settings' window vgs.network Button 'Other Network…' || fail "the comparison Other Network form did not open"
  expect_poll "the comparison join input owns focus" true ipc smoke activeFocusWithin window vgs.network NetworkJoin
  park_pointer
  take_posed "focus-open-$1-network-join-opened"
  type_keys -k Tab || fail "Tab in the network join comparison failed"
  park_pointer
  take_posed "focus-open-$1-network-join-tab"
  expect "the comparison System window closes" ok ipc shell hide window vgs.system
  expect "the comparison forgets its saved fake profile" ok ipc vgs.network invoke action '{"kind":"forget","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}'
  expect_poll "the comparison releases its saved fake profile" False network_shot_known
  expect "Network disables after the comparison" ok ipc shell setPluginEnabled vgs.network false
  device_reply_clear nmcli
  device_reply_clear systemctl
}
focus_open_settings_dialog() { ipc smoke dialogCard "$settings_kind" vgs.settings | py_reply 'import json,sys; print(json.load(sys.stdin)["shown"])'; }

# Network reads S08's mock and command stand-ins. Its pane is a real
# System section, so this shot includes the holder's sidebar and inset.
# The Appearance group of the System window: Motion, Windows, UI and, where
# the tree ships it, Fonts,
# appearance-<mode>-<section>, each enabled for its shot and Set by theme,
# then Windows with a user corner radius of 12 in shell.json,
# appearance-<mode>-windows-radius, which reaches the window itself and
# its flyout radius. Each section is disabled again, and the user file goes
# back as the scene found it.
appearance_radius() { ipc smoke themeValue popover.radius; }
scene_appearance() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-appearance-shot.json" id
  expect "enabling vgs.system for the Appearance shots is allowed" ok ipc shell setPluginEnabled vgs.system true
  for id in vgs.motion vgs.windows vgs.ui vgs.fonts; do
    ships_plugin "$id" || continue
    expect "enabling $id for its shot is allowed" ok ipc shell setPluginEnabled "$id" true
    expect "System → $id summons" ok ipc shell summon window vgs.system "{\"pane\":\"$id\"}"
    expect_poll "System → $id is shown" "[\"$id\"]" window_panes
    expect "the System window's root takes the focus for $id" focused ipc smoke invokeInstance window vgs.system focusInstance ""
    park_pointer
    take "appearance-$1-${id#vgs.}"
  done
  cp -- "$user" "$saved"
  python3 - "$user" <<'PY' || fail "the user file took no corner radius"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
config.setdefault("appearance", {})["windowRadius"] = 12
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
  expect "the configuration reloads with a corner radius" ok ipc shell reloadConfig
  expect_poll "the flyout radius follows the corner radius, 12 * 0.75" 9 appearance_radius
  expect "System → Windows summons with the corner radius" ok ipc shell summon window vgs.system '{"pane":"vgs.windows"}'
  expect_poll "System → Windows is shown with the corner radius" '["vgs.windows"]' window_panes
  expect "the System window's root takes the focus for the corner radius" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  park_pointer
  take "appearance-$1-windows-radius"
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the Appearance shots"
  expect "the configuration reloads as the Appearance shots found it" ok ipc shell reloadConfig
  expect "the System window hides after the Appearance shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Appearance shots" hidden system_shown
  for id in vgs.motion vgs.windows vgs.ui vgs.fonts; do
    ships_plugin "$id" || continue
    expect "disabling $id after its shot is allowed" ok ipc shell setPluginEnabled "$id" false
  done
}

# The Sounds section of the System window over the sound events of
# Notifications, Voice and Jarvis, each enabled for the shots, Jarvis once
# its daemon answers: sounds-<mode>-list, every event with the sound it
# plays; sounds-<mode>-picker, the New notification picker's list open on
# Off and the core's sounds; and sounds-<mode>-off, Jarvis's tones turned
# off and the notification set to Chime in shell.json; and
# sounds-<mode>-voxtype-missing, the Dictation sounds row's line once the
# stand-in is gone, which names the Voice page. Voice reads its
# dictation sounds from a voxtype stand-in that answers the value alone,
# tones on; no shot chooses a dictation value, so nothing is written and
# no service restarts. The player is the harness's pw-play stand-in and no
# shot presses Test, so nothing sounds. The other Appearance sections the
# tree ships are enabled too, so the sidebar holds the whole group whatever
# an earlier scene left disabled. Jarvis is disabled again, the stand-in is
# removed, and the user file, with every other enablement, goes back as
# the scene found it.
sounds_row() { ipc smoke readMatchingDescendant window vgs.sounds FormRow label "$1" "$2"; }
sounds_picker_open() { ipc smoke readMatchingDescendant window vgs.sounds Select currentText "$1" listOpen; }
scene_sounds() { # MODE
  local user="$home/.config/vgshell/shell.json" saved="$sandbox/shell-before-sounds-shot.json" id box px py voice_found
  voice_found="$(plugin_enabled vgs.voice)" || voice_found=unread
  cp -- "$user" "$saved"
  if voice_dictates; then
    voice_stand_ins
  else
    cat >"$shim/voxtype" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'status --follow --extended --format json') printf '{"state":"idle"}\n'; exec sleep infinity ;;
  'config get audio.feedback.enabled --json') printf '{"file_value":true,"key":"audio.feedback.enabled","value":true}\n' ;;
esac
EOF
    chmod 755 "$shim/voxtype"
  fi
  rescan "the Sounds shots' voxtype stand-in is scanned"
  for id in vgs.system vgs.motion vgs.windows vgs.ui vgs.fonts vgs.sounds vgs.notifications vgs.voice vgs.jarvis; do
    ships_plugin "$id" || continue
    expect "enabling $id for the Sounds shots is allowed" ok ipc shell setPluginEnabled "$id" true
  done
  expect_poll "the Jarvis daemon answers hello before the Sounds shots" ready jarvis_started
  # Jarvis requires wlrctl, which the shell finds absent, so enabling it
  # raises its requirement notice, which closes before the shots.
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  expect "System → Sounds summons" ok ipc shell summon window vgs.system '{"pane":"vgs.sounds"}'
  expect_poll "System → Sounds is shown" '["vgs.sounds"]' window_panes
  expect_poll "the section lists Jarvis's own sound" 1 sounds_row "Feedback sounds" chosen
  expect_poll "the section lists the notification sound, off" 0 sounds_row "New notification" chosen
  expect_poll "the section lists voxtype's dictation tones" 1 sounds_row "Dictation sounds" chosen
  expect "the System window's root takes the focus for the Sounds list" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "sounds-$1-list"
  box="$(ipc smoke scopedWindowGeometry window vgs.sounds FormRow "New notification" Select Off)" || box=""
  if read -r px py < <(at_centre "window:System Settings" "$box"); then
    hover "$px" "$py" || fail "hovering the New notification picker failed"
    click "$px" "$py" || fail "clicking the New notification picker failed"
    expect_poll "the New notification picker's list is open" true sounds_picker_open Off
    take_posed "sounds-$1-picker"
    type_keys -k Escape || fail "Escape on the open picker failed"
    expect_poll "the New notification picker's list is closed" false sounds_picker_open Off
  else
    fail "the New notification picker has no box: $box"
  fi
  python3 - "$user" <<'PY' || fail "the user file took no sound choice"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
config.setdefault("sounds", {}).setdefault("vgs.jarvis", {})["feedback"] = ""
config["sounds"].setdefault("vgs.notifications", {})["notification"] = "chime"
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
  expect "the configuration reloads with Jarvis's tones off" ok ipc shell reloadConfig
  expect_poll "the Feedback sounds row shows Off" 0 sounds_row "Feedback sounds" chosen
  expect_poll "the New notification row shows Chime" 1 sounds_row "New notification" chosen
  expect "the System window's root takes the focus for the off event" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "sounds-$1-off"
  voice_stand_ins_removed
  rescan "the Sounds shots' voxtype stand-in is removed for the missing line"
  close_notices
  expect_poll "the Dictation sounds row states voxtype missing in the warning tone" '"warning"' sounds_row "Dictation sounds" warningTone
  expect "the System window's root takes the focus for the missing line" focused ipc smoke invokeInstance window vgs.system focusInstance ""
  take "sounds-$1-voxtype-missing"
  expect "the System window hides after the Sounds shots" ok ipc shell hide window vgs.system
  expect_poll "the System window is gone after the Sounds shots" hidden system_shown
  expect "disabling vgs.jarvis after the Sounds shots is allowed" ok ipc shell setPluginEnabled vgs.jarvis false
  expect_poll "vgs.jarvis is gone after the Sounds shots" absent ipc smoke jarvisProcess
  cp -- "$saved" "$user.next" && mv -T -- "$user.next" "$user" || fail "the user file is put back after the Sounds shots"
  expect "the configuration reloads as the Sounds shots found it" ok ipc shell reloadConfig
  expect_poll "Voice's enablement is as the Sounds shots found it" "$voice_found" plugin_enabled vgs.voice
  voice_stand_ins_removed
  rescan "the Sounds shots' voxtype stand-in is removed"
}

# network_shot_held_chrome: the shot chrome word, `clean` only while the
# first probe network_dns_first_begin armed is still held, so take_raw
# refuses a frame whose capture outlived the pre-report reading.
network_shot_held_chrome() {
  local chrome
  chrome="$(shot_chrome_read)" || chrome=unreadable
  if [[ $chrome == clean ]] && ! network_dns_first_phase held; then chrome=released; fi
  printf '%s\n' "$chrome"
}
# revealText returns the new contentY or a state word with the same exit code.
network_shot_dns_reveal() { # TRANSPORT TYPE LABEL
  local reply status=0
  reply="$("$1" smoke revealText window vgs.system "$2" "$3")" || status=$?
  [[ $status == 0 && $reply =~ ^[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$ ]] && return 0
  row_class=operation fail "DNS capture: revealText failed type=$2 label=[$3] reply=[$reply] status=$status"
  return 1
}
# network_shot_dns_pending MODE LABEL: the pre-report frame, which only a
# shell whose core has not yet reported can draw: a fresh shell whose first
# probe the fixture holds (network_dns_first_begin), its frame taken while
# that probe is held, and the same pane read again once the probe completes.
# The caller restores the profile and shell before any other frame.
network_shot_dns_pending() { # MODE LABEL
  local name="network-$1-dns-pending" reading chrome recorded status=0
  if network_dns_first_begin "$sandbox/network-shot-dns-first.log"; then
    if ! reading="$(network_dns_first_wait '["pending", "", -1, true, true]')"; then
      fail "DNS pending: the held first probe selects the shared field: got $reading"
      status=1
    elif ! network_shot_dns_reveal network_dns_first_ipc Field "$2"; then
      status=1
    else
      park_pointer
      if ! chrome="$(clean_shot_chrome)"; then
        fail "shot $name not taken: chrome $chrome"
        status=1
      else
        SHOT_CHROME_READER=network_shot_held_chrome SHOT_CHROME_REQUIRE=clean take_raw "$name"
        recorded="$(tail -n 1 -- "$SHOT_DIR/shots.tsv" 2>/dev/null | cut -f1)" || recorded=""
        [[ $recorded == "$name" ]] || { fail "DNS pending: $name was not recorded while the probe was held"; status=1; }
      fi
    fi
    network_dns_first_complete || status=1
  else
    status=1
  fi
  return "$status"
}

scene_network() { # MODE
  devices_ready network-shot || return 0
  source "$checkout/scripts/smoke/network-dns.sh"
  network_dns_setup
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "the network shot has a saved fake profile" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" prepare
  expect "the network shot has two wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" wired
  device_reply nmcli 0 $'GENERAL.DEVICE:wlan0\nIP4.ADDRESS[1]:192.0.2.2/24' -t device show wlan0
  device_reply nmcli 0 $'GENERAL.DEVICE:enp10s0\nGENERAL.TYPE:ethernet\nGENERAL.STATE:100 (connected)\nIP4.ADDRESS[1]:192.0.2.10/24\nIP4.GATEWAY:192.0.2.1' -t device show enp10s0
  expect "Network enables for its shot" ok ipc shell setPluginEnabled vgs.network true
  expect "System enables for the network shot" ok ipc shell setPluginEnabled vgs.system true
  expect "Network's pane summons" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect_poll "Network's pane is mounted" shown network_shot_shown
  expect_poll "Network's pane reads the saved mock" '[["VGS Smoke Wi-Fi", "Wpa2Psk", true]]' network_shot_names
  park_pointer
  take "network-$1-pane"
  expect "the Wi-Fi device details are closed" '""' ipc smoke readDescendant window vgs.network NetworkBody openDetails
  network_shot_wifi_take "$1" closed || return
  click_in 'window:System Settings' window vgs.network "$disclosure_row" 'Wi-Fi device' || fail "the Wi-Fi device did not open"
  expect_poll "the Wi-Fi device details show their fake address" '{"visible":true,"rows":[["GENERAL.DEVICE","wlan0"],["IP4.ADDRESS[1]","192.0.2.2/24"]]}' ipc smoke networkDetails window
  network_shot_wifi_take "$1" open || return
  click_in 'window:System Settings' window vgs.network "$disclosure_row" 'Wi-Fi device' || fail "the Wi-Fi device did not close"
  expect_poll "the Wi-Fi device details close after the shot" '""' ipc smoke readDescendant window vgs.network NetworkBody openDetails
  local dns_case dns_want dns_notice dns_managed dns_before dns_label='DNS provider'
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'label: "Provider"'; then dns_label=Provider; fi
  while IFS='|' read -r dns_case dns_want; do
    if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-dns-provider"'; then
      network_dns_refresh "$dns_case"
      expect_poll "DNS $dns_case: the captured probe selects the shared field" "$dns_want" network_dns_reading
      ipc smoke revealText window vgs.system Field "$dns_label" >/dev/null || fail "DNS $dns_case: the field did not scroll into view"
    else
      # The before revision has no DNS field. Frame the same bottom part
      # of Network, where the field is added above the Bar section.
      ipc smoke revealText window vgs.system Field 'Show disconnected icon' >/dev/null || fail "DNS before: Network's last field did not scroll into view"
    fi
    park_pointer
    take "network-$1-dns-$dns_case"
    # Every probe reading has the same before view, with no DNS field.
    # One observed frame is the baseline for all of its after readings.
    tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-dns-provider"' || break
  done <<'DNSCAPTURES'
default|["default", "default", 2, false, false]
cloudflare|["ready", "cloudflare", 0, false, false]
google|["ready", "google", 1, false, false]
custom|["ready", "custom", 3, false, false]
foreign|["foreign", "", -1, false, true]
partial|["partial", "", -1, false, true]
unknown|["unavailable", "", -1, true, true]
denied|["unavailable", "", -1, true, true]
absent|["unavailable", "", -1, true, true]
nixos-default|["default", "default", 2, false, true]
nixos-foreign|["foreign", "", -1, false, true]
DNSCAPTURES
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-dns-provider"'; then
    # Each of its failures is already counted where it happened.
    network_shot_dns_pending "$1" "$dns_label" || :
    network_dns_first_end || return 1
    expect "DNS choices: Network's pane summons in the restored shell" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
    expect_poll "DNS choices: Network's pane is mounted in the restored shell" shown network_shot_shown
    network_dns_refresh default
    expect_poll "DNS choices: network default is selected" '["default", "default", 2, false, false]' network_dns_reading
    ipc smoke revealText window vgs.system Field "$dns_label" >/dev/null || fail "DNS choices: the field did not scroll into view"
    click_in 'window:System Settings' window vgs.network Select 'Network default' || fail "DNS choices: the list did not open"
    expect_poll "DNS choices: the list opens" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen
    park_pointer
    take_posed "network-$1-dns-choices"
    type_keys -k Escape
    # The default choice on an unmatched reading explains the required
    # next step. Its notice is above the field, so capture it separately.
    # Even a regressed choice reaches only the stand-in terminal.
    terminal_stand_in
    capture_terminal_ready
    # The Linux notices show identical text. Place NixOS guidance between
    # them so each capture follows a visible change.
    for dns_case in foreign nixos-foreign partial; do
      dns_before=$failures
      expect "DNS $dns_case: the notice starts with a fresh pane" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
      network_dns_refresh "$dns_case"
      if [[ $dns_case == *foreign ]]; then dns_want='["foreign", "", -1, false, true]'; else dns_want='["partial", "", -1, false, true]'; fi
      if [[ $dns_case == nixos-foreign ]]; then
        dns_managed=true
        dns_notice='NixOS manages these settings. Remove the DNS lines from your system configuration and rebuild it to use network defaults.'
      else
        dns_managed=false
        dns_notice='Choose a provider and finish its setup first. Then choose Network default to restore the servers VGS replaced.'
      fi
      expect_poll "DNS $dns_case: the notice starts from an unmatched reading" "$dns_want" network_dns_reading
      # Both foreign readings share the field tuple, but choose different guidance.
      expect_poll "DNS $dns_case: the probe reports the matching configuration ownership" "$dns_managed" network_shot_dns_managed
      [[ $failures == "$dns_before" ]] || continue
      network_shot_dns_reveal ipc Field "$dns_label" || continue
      click_in 'window:System Settings' window vgs.network Select '' || fail "DNS $dns_case: the list did not open"
      expect_poll "DNS $dns_case: the notice choice list opens" true ipc smoke readMatchingDescendant window vgs.network Select objectName network-dns-provider listOpen
      type_keys -k Home -k Down -k Down -k Return
      expect_poll "DNS $dns_case: the default choice shows the matching guidance" "$dns_notice" network_shot_dns_problem
      [[ $failures == "$dns_before" ]] || continue
      network_shot_dns_reveal ipc Callout "$dns_notice" || continue
      park_pointer
      take "network-$1-dns-$dns_case-default-notice"
    done
  fi
  expect "Network's pane resets after DNS shots" ok ipc shell summon window vgs.system '{"pane":"vgs.network"}'
  expect "Other Network is revealed for its form shot" scrolled network_shot_other_reveal
  click_in 'window:System Settings' window vgs.network Button 'Other Network…' || fail "Other Network did not open for its shot"
  expect_poll "the hidden PSK form takes focus" true ipc smoke activeFocusWithin window vgs.network NetworkJoin
  type_keys 'Hidden office Wi-Fi'
  type_keys -k Tab
  type_keys -k Tab
  type_keys 'network-shot-synthetic-password'
  park_pointer
  take_posed "network-$1-other-psk"
  # Click the existing shared Select; Down chooses Enterprise without a popup.
  click_in 'window:System Settings' window vgs.network Select 'WPA/WPA2 Personal' || fail "the security choice did not open"
  type_keys -k Down -k Return
  expect_poll "the enterprise form is selected" true ipc smoke readDescendant window vgs.network NetworkJoin enterprise
  click_in 'window:System Settings' window vgs.network Select 'PEAP / MSCHAPv2' || fail "the enterprise method choice did not open"
  type_keys -k Down -k Return
  expect "the enterprise shot chooses TTLS" 1 ipc smoke readMatchingDescendant window vgs.network Select objectName network-join-method currentIndex
  type_keys -k Tab
  type_keys 'office.user'
  type_keys -k Tab
  type_keys 'auth.example.com'
  type_keys -k Tab
  type_keys 'network-shot-synthetic-password'
  park_pointer
  take_posed "network-$1-other-enterprise"
  expect "Cancel is revealed after the enterprise shot" scrolled network_shot_cancel_reveal
  click_in 'window:System Settings' window vgs.network Button Cancel || fail "the form did not close after its shot"
  expect_poll "the Other Network shot releases its form" absent ipc smoke readDescendant window vgs.network NetworkJoin result
  expect "enp10s0 scrolls into view" scrolled network_shot_reveal
  click_in "window:System Settings" window vgs.network "$disclosure_row" enp10s0 || fail "the click on enp10s0 failed"
  expect_poll "enp10s0's details draw" True network_shot_details
  park_pointer
  take "network-$1-pane-details"
  expect "the network System window closes" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.network || fail "the click on the network widget failed"
  expect_poll "the network widget opens its panel" shown network_shot_panel
  park_pointer
  take "network-$1-dropdown"
  # The saved profile's activation fails on its password, so the service
  # prompts, as the network row's net_reprompt drives it. A tree from
  # before the prompt's Dialog draws the password field in the list.
  expect "the network shot starts the saved profile" ok ipc vgs.network invoke action '{"kind":"connect","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}'
  expect_poll "the network shot's activation is pending" connect network_shot_action
  expect "the network shot's mock refuses the saved password" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" fail
  expect_poll "the network shot's service prompts" True network_shot_prompt
  expect "the network shot's failed activation is removed" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" drop-active
  if tree_has shell/plugins/vgs.network/NetworkBody.qml 'objectName: "network-prompt"'; then
    expect_poll "the password dialog shows in the dropdown" true ipc smoke readMatchingDescendant panel vgs.network Dialog objectName network-prompt visible
    expect_poll "the password dialog focuses its empty masked field" '{"masked":true,"length":0,"focused":true}' ipc smoke networkField panel
  else
    expect_poll "the password field shows in the dropdown's list" true ipc smoke readMatchingDescendant panel vgs.network TextField objectName network-password visible
  fi
  park_pointer
  take_posed "network-$1-dropdown-password"
  expect "the network shot cancels its prompt" ok ipc vgs.network invoke action '{"kind":"cancel"}'
  expect_poll "the network shot's prompt ends" False network_shot_prompt
  expect "the network panel hides" ok ipc shell hide panel vgs.network
  expect "the network shot forgets its saved fake profile" ok ipc vgs.network invoke action '{"kind":"forget","key":"[\"wlan0\",\"VGS Smoke Wi-Fi\"]"}'
  expect_poll "the network shot releases its saved fake profile" False network_shot_known
  expect "the network shot removes its wired fake devices" ok python3 "$repo/scripts/smoke/fixtures/devices/network.py" "unix:path=$rt_dir/system-bus" unwired
  expect "Network disables after its shot" ok ipc shell setPluginEnabled vgs.network false
  device_reply_clear nmcli
  device_reply_clear systemctl
  network_dns_restore
}
backend_widget_shots() { # NAME MODE
  park_pointer
  take "$1-$2-bar"
  hover_widget "the pointer rests on the $1 widget" "vgs.$1" || return
  expect_poll "the $1 tooltip opens over its backend fixture" true tooltip_opened "vgs.$1"
  take_posed "$1-$2-tooltip"
  park_pointer
  expect_poll "the $1 tooltip closes" false tooltip_opened "vgs.$1"
}
# The pane and widget shots run over the design's tailnet, whose account
# list is accounts.json, so the account row and its list name one account,
# and with the two devices connected in of the smoke row's inbound.ss,
# from an `ss` stand-in, since the sandbox's own sockets hold no tailnet.
tailscale_shot_prepare() {
  devices_ready tailscale-shot || return 1
  printf '#!/usr/bin/env bash\nexec cat -- %q\n' "$checkout/scripts/fixtures/tailscale/inbound.ss" >"$shim/ss.next" \
    && chmod 755 "$shim/ss.next" && mv -f -- "$shim/ss.next" "$shim/ss" || { fail "the Tailscale shot's ss stand-in could not be written"; return 1; }
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/sheet.json")" status --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/accounts.json")" switch --list --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/suggest-none.txt")" exit-node suggest
  device_reply tailscale 0 "$(id -un)" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  expect "Tailscale enables for its shot" ok ipc shell setPluginEnabled vgs.tailscale true
  tree_rescan "the Tailscale shot reads the running daemon"
}
tailscale_starting_ink() {
  local spinner foreground
  spinner="$(ipc smoke readDescendant "$(bar_key)" vgs.tailscale Spinner color)" || return 1
  foreground="$(ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem foreground)" || return 1
  printf 'tailscale-starting-ink: spinner=%s foreground=%s\n' "$spinner" "$foreground" >&2
  python3 -c 'import json,sys
try:
    colors = [json.loads(value) for value in sys.argv[1:]]
    valid = all(isinstance(color, dict) and color.get("valid") is True and isinstance(color.get("rgba"), int) for color in colors)
    print("matched" if valid and colors[0]["rgba"] == colors[1]["rgba"] else "different")
except (ValueError, TypeError):
    print("unreadable")' "$spinner" "$foreground"
}
tailscale_starting_shot() { # MODE
  local starting
  starting="$(python3 -c 'import json,sys; value=json.load(open(sys.argv[1])); value["BackendState"]="Starting"; print(json.dumps(value))' "$repo/scripts/fixtures/tailscale/running.json")" || { fail "the starting Tailscale fixture is unreadable"; return; }
  device_reply tailscale 0 "$starting" status --json
  expect "Tailscale refreshes over its starting fixture" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the starting Tailscale widget spins" true ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem spinning
  expect "the starting Tailscale spinner uses its bar foreground" matched tailscale_starting_ink
  park_pointer
  take "tailscale-$1-starting-widget"
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/sheet.json")" status --json
  expect "Tailscale restores its running fixture" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the restored Tailscale widget stops spinning" false ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem spinning
}
tailscale_shot_finish() {
  expect "Tailscale disables after its shot" ok ipc shell setPluginEnabled vgs.tailscale false
  device_reply_clear tailscale
  device_reply_clear systemctl
  rm -f -- "${shim:?}/ss"
}
tailscale_shot_inbound() { ipc smoke readMatchingDescendant panel vgs.tailscale Disclosure objectName tailscale-inbound "$1"; }
scene_tailscale-starting() { # MODE
  tailscale_shot_prepare || return 0
  tailscale_starting_shot "$1"
  tailscale_shot_finish
}
scene_tailscale() { # MODE
  tailscale_shot_prepare || return 0
  tailscale_shot_views "$1"
  tailscale_shot_finish
}
# The pane, dropdown and widget shots of scene_tailscale. A step that
# stops the shots records its failure and returns 0, so the scene's
# teardown still runs. The scene calls this outside any condition: there
# errexit still ends the run at a failure nothing recorded, where a call
# in an || list would run this body with errexit off.
tailscale_shot_views() { # MODE
  expect "System enables for the Tailscale shot" ok ipc shell setPluginEnabled vgs.system true
  expect "the Tailscale pane summons" ok ipc shell summon window vgs.system '{"pane":"vgs.tailscale"}'
  expect_poll "the Tailscale pane reads its fixture" '["running", 2]' tailscale_shot_read
  park_pointer
  take "tailscale-$1-pane"
  expect "the last Tailscale setting scrolls into the pane" scrolled tailscale_shot_end
  park_pointer
  take "tailscale-$1-pane-end"
  # While this device waits for approval the pane keeps the account and
  # this device.
  tailscale_shot_status NeedsMachineAuth
  expect "Tailscale reads this device waiting for approval" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the Tailscale pane reads waiting for approval" '["needs-approval", 2]' tailscale_shot_read
  expect "the approval pane scrolls to its top" top tailscale_shot_top
  take "tailscale-$1-pane-approval"
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/sheet.json")" status --json
  expect "Tailscale reads its running fixture after the approval shot" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the Tailscale pane reads its running fixture again" '["running", 2]' tailscale_shot_read
  expect "the Tailscale System window closes" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.tailscale || fail "the click on the Tailscale widget failed"
  expect_poll "the Tailscale dropdown opens" shown tailscale_shot_panel
  park_pointer
  take "tailscale-$1-dropdown"
  # A tree that draws who is connected to this device opens that row.
  local inbound
  inbound="$(tailscale_shot_inbound visible)" || { fail "the Tailscale dropdown's Connected to this device row is unreadable"; return 0; }
  if [[ $inbound == true ]]; then
    tailscale_flyout_tab_to "[\"$disclosure_row\",\"Connected to this device\"]" || return 0
    type_keys -k space || fail "Space on the Connected to this device row failed"
    expect_poll "the Connected to this device row opens" true tailscale_shot_inbound expanded
    park_pointer
    take "tailscale-$1-dropdown-connected"
  fi
  expect "the Tailscale dropdown hides" ok ipc shell hide panel vgs.tailscale
  backend_widget_shots tailscale "$1" || return 0
  tailscale_starting_shot "$1"
}
tailscale_shot_end() { ipc smoke revealText window vgs.system Field "Check every" | py_reply 'import sys; s=sys.stdin.read().strip(); print("scrolled" if s.replace(".", "", 1).isdigit() else s)'; }
tailscale_shot_panel() {
  local geometry
  geometry="$(ipc smoke instanceGeometry panel vgs.tailscale)" || return $?
  [[ $geometry != absent ]] && echo shown || echo hidden
}
# tailscale_shot_status STATE: the design's tailnet with BackendState STATE
# as the stand-in's status answer.
tailscale_shot_status() { # STATE
  local doc
  doc="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); d["BackendState"]=sys.argv[2]; print(json.dumps(d))' "$repo/scripts/fixtures/tailscale/sheet.json" "$1")" || { fail "the $1 Tailscale fixture is unreadable"; return 1; }
  device_reply tailscale 0 "$doc" status --json
}
# The pane's state line revealed in the System window, which holds the
# pane's scroll area, rests the pane at its top: `top`, else the probe's
# reply.
tailscale_shot_top() { ipc smoke revealText window vgs.system Label "Waiting for approval" | py_reply 'import sys; s=sys.stdin.read().strip(); print("top" if s in ("0", "0.0") else s)'; }
tailscale_shot_read() { ipc smoke readDescendant window vgs.tailscale TailscaleBody tailscale | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps([v["state"], len(v["accounts"])]))'; }
# tailscale-flyout, taken only when named: the Tailscale flyout and bar icon
# in each state the design's sheets draw (VGS-1923 sheet spec sheets 1 to 5
# and the VGS-1937 revision's v2-bar-icons and v2-tailscale-flyout), over
# the design's stand-in tailnet, scripts/fixtures/tailscale/sheet.json, and
# for a search past its ceiling sheet-cities.json, which adds Mullvad's
# further cities. Each shot's live reading goes to tailscale-states.tsv: scene, file and the
# published state, the flyout's view, the item holding the keys and the
# bar icon, read just before the shot. A stand-over of the tailscale
# stand-in answers `status --json` as a daemon that is off while its
# marker exists; the core's steps read through the stand-in linked into the
# fakes' system tree, as scene_tailscale-locked links it.
tailscale_fixture() { printf '%s/scripts/fixtures/tailscale/%s' "$repo" "$1"; }
# tailscale_flyout_status STATE [EXIT]: the design's tailnet with
# BackendState STATE, and with no exit node in use when EXIT is `none`, as
# the stand-in's status answer, read by a refresh.
tailscale_flyout_status() { # STATE [EXIT]
  local doc
  doc="$(python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
d["BackendState"] = sys.argv[2]
if sys.argv[3] == "none":
    for peer in d["Peer"].values(): peer["ExitNode"] = False
print(json.dumps(d))' "$(tailscale_fixture sheet.json)" "$1" "${2:-}")" || return 1
  device_reply tailscale 0 "$doc" status --json
  ipc vgs.tailscale invoke refresh ""
}
# tailscale_flyout_published [KEY]: the published [state, text], or KEY of
# the `tailscale` value as JSON.
tailscale_flyout_published() {
  ipc smoke statusValues vgs.tailscale | py_reply 'import json,sys
v = json.load(sys.stdin).get("tailscale")
key = sys.argv[1] if len(sys.argv) > 1 else ""
print("unpublished" if v is None else json.dumps(v[key] if key else [v["state"], v["text"]]))' "$@"
}
tailscale_flyout_suggestion() { tailscale_flyout_published suggestion | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(None if v is None else v["name"]))'; }
tailscale_flyout_accounts() { tailscale_flyout_published accounts | py_reply 'import json,sys; print(json.dumps([a["id"] for a in json.load(sys.stdin)]))'; }
tailscale_flyout_setup() { ipc smoke statusValues vgs.tailscale | py_reply 'import json,sys; v=json.load(sys.stdin).get("setup"); print("unpublished" if v is None else v.get("action", "none"))'; }
tailscale_flyout_warning() { ipc smoke readInstance "$(bar_key)" vgs.tailscale view | py_reply 'import json,sys; print(str(json.load(sys.stdin)["warning"]).lower())'; }
tailscale_flyout_bar() { ipc smoke readDescendant "$(bar_key)" vgs.tailscale BarItem "$1"; }
# `true` once the chooser's search matches more than it draws.
tailscale_flyout_search_counted() { ipc smoke readDescendant panel vgs.tailscale ExitNodes searchMatches | py_reply 'import json,sys; print(str(len(json.load(sys.stdin)) > 20).lower())'; }
# The flyout's body scrolled to its end: `moved`, else the probe's reply.
tailscale_flyout_scroll_end() { ipc smoke scrollTo panel vgs.tailscale 100000 | py_reply 'import json,sys; t=sys.stdin.read(); v=json.loads(t) if t.startswith("[") else None; print("moved" if v and v[0] > 0 else t.strip())'; }
tailscale_flyout_focus() { ipc smoke activeFocusItem panel vgs.tailscale; }
tailscale_flyout_view() { ipc smoke readInstance panel vgs.tailscale view; }
tailscale_flyout_named() { ipc smoke readMatchingDescendant panel vgs.tailscale "$1" objectName "$2" "$3"; }
# The live reading a shot's tailscale-states.tsv line records.
tailscale_flyout_reading() {
  local values view focus icon spinning
  values="$(ipc smoke statusValues vgs.tailscale)" || return 1
  view="$(tailscale_flyout_view)" || view=unread
  focus="$(tailscale_flyout_focus)" || focus=unread
  icon="$(tailscale_flyout_bar iconName)" || icon=unread
  spinning="$(tailscale_flyout_bar spinning)" || spinning=unread
  python3 -c 'import json,sys
v = json.loads(sys.argv[1]).get("tailscale") or {}
print("state=%s text=%s exit=%s suggestion=%s accounts=%d view=%s focus=%s icon=%s spinning=%s" % (
    v.get("state"), json.dumps(v.get("text")), json.dumps((v.get("exit") or {}).get("name")),
    json.dumps((v.get("suggestion") or {}).get("name")), len(v.get("accounts") or []), sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5]))' \
    "$values" "$view" "$focus" "$icon" "$spinning"
}
# tailscale_flyout_take NAME [posed]: shot NAME, at rest or posed (a focus
# ring or a tooltip shows), with its reading recorded first.
tailscale_flyout_take() { # NAME [posed]
  local reading
  reading="$(tailscale_flyout_reading)" || reading=unreadable
  printf '%s\t%s\t%s\n' tailscale-flyout "$1.png" "$reading" >>"$SHOT_DIR/tailscale-states.tsv" || { fail "shot $1 not taken: its tailscale-states.tsv line was not written"; return; }
  if [[ ${2:-} == posed ]]; then take_posed "$1"; else take "$1"; fi
}
# tailscale_flyout_tab_to WANT: Tab until the flyout's keys are on WANT, up
# to 20 presses, each waiting up to 1 s for the reading to move.
tailscale_flyout_tab_to() { # WANT
  local at before
  at="$(tailscale_flyout_focus)" || at=unreadable
  for _ in $(seq 1 20); do
    [[ $at == "$1" ]] && return 0
    before="$at"
    type_keys -k Tab || { fail "Tab in the Tailscale flyout failed at $at"; return 1; }
    for _ in $(seq 1 10); do
      at="$(tailscale_flyout_focus)" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
  [[ $at == "$1" ]] || { fail "Tab never reached $1 in the Tailscale flyout: at $at"; return 1; }
}
# The shots of scene_tailscale-flyout, over its stand-in and its DIR of
# markers. A failed step stops them as one stops tailscale_shot_views.
tailscale_flyout_shots() { # MODE DIR
  local mode="$1" dir="$2"
  # The bar icon, v2-bar-icons' Tailscale strip.
  tailscale_flyout_bar_shot "$mode" exit-node '"earth-lock"' false || return 0
  expect "Tailscale reads the tailnet with no exit node" ok tailscale_flyout_status Running none
  expect_poll "Tailscale publishes Connected" '["running", "Connected"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" connected '"route"' false || return 0
  expect "Tailscale reads the tailnet starting" ok tailscale_flyout_status Starting
  expect_poll "Tailscale publishes Starting" '["starting", "Starting"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" starting '"route-off"' true || return 0
  expect "Tailscale reads the tailnet off" ok tailscale_flyout_status Stopped
  expect_poll "Tailscale publishes Off" '["stopped", "Off"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" off '"route-off"' false || return 0
  device_reply tailscale 0 "$(<"$(tailscale_fixture logged-out.json)")" status --json
  expect "Tailscale reads the tailnet signed out" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes Signed out" '["signed-out", "Signed out"]' tailscale_flyout_published
  tailscale_flyout_bar_shot "$mode" signed-out '"route-off"' false || return 0
  : >"$dir/service-off"
  device_reply systemctl 3 "" is-active --quiet tailscaled.service
  tree_rescan "the Tailscale flyout shots probe the stopped service"
  expect "Tailscale reads the service off" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes the service off" '["service-off", "The Tailscale service is off."]' tailscale_flyout_published
  expect_poll "the service-off icon draws the warning tone" true tailscale_flyout_warning
  tailscale_flyout_bar_shot "$mode" service-off '"route-off"' false || return 0

  # Service off, with Enable on the locked switch (tailscale-flyout-c).
  expect_poll "a stopped service offers Enable for its flyout" enable tailscale_flyout_setup
  tailscale_flyout_open "the service-off shot" || return 0
  expect_poll "the service-off flyout offers Enable" true tailscale_flyout_named RowAction tailscale-setup visible
  tailscale_flyout_take "tailscale-flyout-$mode-service-off"
  rm -f -- "${dir:?}/service-off"
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  tree_rescan "the Tailscale flyout shots find the service running again"

  # Main, Account open with the keys on Sign out, the sign-out
  # confirmation (v2-tailscale-flyout), then account and devices open with
  # Copied (tailscale-flyout-a).
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet.json)")" status --json
  expect "Tailscale reads the design's tailnet again" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes the exit node in use again" '["running", "Connected through Stockholm, Sweden"]' tailscale_flyout_published
  expect_poll "Tailscale publishes the suggestion again" '"Stockholm, Sweden"' tailscale_flyout_suggestion
  tailscale_flyout_open "the main shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-main"
  expect_poll "the account card is visible" true tailscale_flyout_named Card tailscale-accounts-card visible
  tailscale_flyout_tab_to '["IconButton","Sign out"]' || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-account-sign-out-focus" posed
  type_keys -k Return || fail "Return on Sign out failed"
  expect_poll "Sign out's confirmation opens on Cancel" '["Button","Cancel"]' tailscale_flyout_focus
  tailscale_flyout_take "tailscale-flyout-$mode-sign-out-confirm" posed
  type_keys -k Return || fail "Return on Cancel failed"
  expect_poll "Cancel returns the keys to Sign out" '["IconButton","Sign out"]' tailscale_flyout_focus
  tailscale_flyout_tab_to "[\"$disclosure_row\",\"Network devices\"]" || return 0
  type_keys -k space || fail "Space on the network devices row failed"
  expect_poll "the network devices row opens" true tailscale_flyout_named Disclosure tailscale-network-devices expanded
  # This device's row, the Tab stop before the network devices row, copies
  # on Return, as its copy icon does on a click.
  type_keys -M shift -k Tab -m shift || fail "Shift+Tab to this device failed"
  # A tree that draws who is connected to this device holds that row
  # between the two.
  local inbound
  inbound="$(tailscale_flyout_named Disclosure tailscale-inbound visible)" || { fail "the flyout's Connected to this device row is unreadable"; return 0; }
  if [[ $inbound == true ]]; then
    expect_poll "the keys reach who is connected" "[\"$disclosure_row\",\"Connected to this device\"]" tailscale_flyout_focus
    type_keys -M shift -k Tab -m shift || fail "Shift+Tab past who is connected failed"
  fi
  expect_poll "the keys reach this device" '["DeviceRow","desk"]' tailscale_flyout_focus
  type_keys -k Return || fail "Return on this device failed"
  expect_poll "Copy reads Copied" true ipc smoke readDescendant panel vgs.tailscale CopyText confirming
  tailscale_flyout_take "tailscale-flyout-$mode-account-devices-copied" posed

  # The device rows (VGS-2109): this device's copy icon, Connect in
  # terminal before copy on the devices that run an ssh server, copy alone
  # on a phone; each icon's tooltip, and Copied after a click.
  tailscale_flyout_open "the device row shots" || return 0
  tailscale_flyout_tab_to "[\"$disclosure_row\",\"Network devices\"]" || return 0
  type_keys -k space || fail "Space on the network devices row failed"
  expect_poll "the network devices row opens for the row shots" true tailscale_flyout_named Disclosure tailscale-network-devices expanded
  expect_poll "attic-nas draws Connect in terminal" true tailscale_flyout_named IconButton nSHEET0003CNTRL/connect visible
  expect_poll "pixel draws copy" true tailscale_flyout_named IconButton nSHEET0004CNTRL/copy visible
  expect "pixel draws no Connect in terminal" absent tailscale_flyout_named IconButton nSHEET0004CNTRL/connect visible
  tailscale_flyout_take "tailscale-flyout-$mode-device-rows"
  # A network row's menu, from Shift+F10: it holds the row's icons and
  # hangs from them, since the row draws no overflow button.
  type_keys -k Tab || fail "Tab to the network devices' list failed"
  expect_poll "the keys reach attic-nas for its menu" '["DeviceRow","attic-nas"]' tailscale_flyout_focus
  type_keys -M shift -k F10 -m shift || fail "Shift+F10 on attic-nas failed"
  expect_poll "attic-nas's menu opens" true tailscale_flyout_menu_shown
  tailscale_flyout_take "tailscale-flyout-$mode-device-menu" posed
  type_keys -k Escape || fail "Escape from attic-nas's menu failed"
  expect_poll "the menu closes" false tailscale_flyout_menu_shown
  type_keys -M shift -k Tab -m shift || fail "Shift+Tab to the network devices row failed"
  expect_poll "the keys return to the network devices row" "[\"$disclosure_row\",\"Network devices\"]" tailscale_flyout_focus
  expect "the device rows scroll to their end" moved tailscale_flyout_scroll_end
  tailscale_flyout_take "tailscale-flyout-$mode-device-rows-end"
  ipc smoke scrollTo panel vgs.tailscale 0 >/dev/null || fail "the flyout did not scroll back to its top"
  tailscale_flyout_icon_tip "Copy" "this device's copy" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-copy-tooltip" posed
  tailscale_flyout_icon_tip "Connect in terminal" "attic-nas's Connect in terminal" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-connect-tooltip" posed
  # Copied under the pointer: the copy runs from the row's Return, since a
  # press on the icon closes its tooltip until the pointer leaves.
  type_keys -M shift -k Tab -m shift || fail "Shift+Tab to this device failed"
  expect_poll "the keys reach this device for Copied" '["DeviceRow","desk"]' tailscale_flyout_focus
  tailscale_flyout_icon_tip "Copy" "this device's copy before Copied" || return 0
  type_keys -k Return || fail "Return on this device failed"
  expect_poll "this device's copy reads Copied" '"Copied"' tailscale_flyout_named IconButton tailscale-self-copy label
  expect_poll "the copy icon's tooltip reads Copied" '"Copied"' tailscale_flyout_tip
  tailscale_flyout_take "tailscale-flyout-$mode-copied-tooltip" posed
  park_pointer

  # The Exit nodes view, Sweden's view, a search and no match
  # (tailscale-flyout-a and -b).
  tailscale_flyout_open "the Exit nodes shots" || return 0
  tailscale_flyout_tab_to "[\"$exit_row\",\"Exit node\"]" || return 0
  type_keys -k Return || fail "Return on the exit node row failed"
  expect_poll "the Exit nodes view opens on its search field" '["TextField",""]' tailscale_flyout_focus
  expect_poll "the Exit nodes view lists Recommended first" '"recommended"' ipc smoke readMatchingDescendant panel vgs.tailscale DeviceList objectName tailscale-exit-top currentKey
  tailscale_flyout_take "tailscale-flyout-$mode-exit-nodes" posed
  type_keys -k Down || fail "Down from the search field failed"
  tailscale_flyout_tab_to '["DeviceRow","Germany"]' || return 0
  type_keys -k Down || fail "Down on the countries failed"
  expect_poll "the countries reach Sweden" '["DeviceRow","Sweden"]' tailscale_flyout_focus
  expect "the countries' selection is Sweden" '"SE"' tailscale_flyout_named DeviceList tailscale-exit-countries currentKey
  type_keys -k Return || fail "Return on Sweden failed"
  expect_poll "Sweden's view opens" '"country"' tailscale_flyout_view
  tailscale_flyout_take "tailscale-flyout-$mode-country" posed
  type_keys -k Escape || fail "Escape from Sweden's view failed"
  expect_poll "Escape returns to the Exit nodes view" '"exit-nodes"' tailscale_flyout_view
  type_keys -k Escape || fail "Escape from the Exit nodes view failed"
  expect_poll "Escape returns to the main view" '"main"' tailscale_flyout_view
  expect_poll "the exit node row holds the keys" "[\"$exit_row\",\"Exit node\"]" tailscale_flyout_focus
  type_keys -k Return || fail "Return on the exit node row failed"
  expect_poll "the search field takes the keys" '["TextField",""]' tailscale_flyout_focus
  type_keys zur || fail "typing the search failed"
  expect_poll "the search reads zur" '"zur"' ipc smoke readDescendant panel vgs.tailscale ExitNodes query
  tailscale_flyout_take "tailscale-flyout-$mode-search" posed
  type_keys -k BackSpace -k BackSpace -k BackSpace xyz || fail "retyping the search failed"
  expect_poll "the search matches nothing" true tailscale_flyout_named EmptyState tailscale-exit-no-match visible
  tailscale_flyout_take "tailscale-flyout-$mode-no-match" posed
  # A search past the ceiling over Mullvad's further cities, scrolled to
  # its count.
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet-cities.json)")" status --json
  expect "Tailscale reads Mullvad's further cities" ok ipc vgs.tailscale invoke refresh ""
  type_keys -k BackSpace -k BackSpace -k BackSpace united || fail "typing the long search failed"
  expect_poll "the long search draws its ceiling of rows" 20 tailscale_flyout_named DeviceList tailscale-exit-search count
  expect_poll "the long search counts its matches" true tailscale_flyout_search_counted
  expect "the long search scrolls to its count" moved tailscale_flyout_scroll_end
  tailscale_flyout_take "tailscale-flyout-$mode-search-more" posed

  # The other states (tailscale-flyout-c and -d).
  expect "Tailscale reads the tailnet off for its flyout" ok tailscale_flyout_status Stopped
  expect_poll "Tailscale publishes Off for its flyout" '["stopped", "Off"]' tailscale_flyout_published
  tailscale_flyout_open "the off shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-off"
  expect "Tailscale reads the tailnet starting for its flyout" ok tailscale_flyout_status Starting
  expect_poll "Tailscale publishes Starting for its flyout" '["starting", "Starting"]' tailscale_flyout_published
  tailscale_flyout_open "the starting shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-starting"
  device_reply tailscale 0 "$(<"$(tailscale_fixture logged-out.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts-signed-out.json)")" switch --list --json
  expect "Tailscale reads the tailnet signed out for its flyout" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes Signed out for its flyout" '["signed-out", "Signed out"]' tailscale_flyout_published
  expect_poll "Tailscale publishes the other account alone" '["c3d4"]' tailscale_flyout_accounts
  tailscale_flyout_open "the signed-out shot" || return 0
  expect_poll "the signed-out flyout retains its account list" true tailscale_flyout_named DeviceList tailscale-accounts visible
  tailscale_flyout_take "tailscale-flyout-$mode-signed-out"
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts.json)")" switch --list --json
  expect "Tailscale reads the tailnet waiting for approval" ok tailscale_flyout_status NeedsMachineAuth
  expect_poll "Tailscale publishes Waiting for approval" '["needs-approval", "Waiting for approval"]' tailscale_flyout_published
  tailscale_flyout_open "the approval shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-approval"
  device_reply tailscale 1 "" status --json
  expect "Tailscale reads a daemon that does not answer" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "Tailscale publishes Not answering" '["unavailable", "Not answering"]' tailscale_flyout_published
  tailscale_flyout_open "the not answering shot" || return 0
  tailscale_flyout_take "tailscale-flyout-$mode-not-answering"
  device_reply tailscale 0 "" get operator
  expect "Tailscale reads the design's tailnet for the access shot" ok tailscale_flyout_status Running
  tree_rescan "the Tailscale flyout shots probe the unset operator"
  expect_poll "an unset operator offers Allow for the access shot" allow tailscale_flyout_setup
  tailscale_flyout_open "the access-needed shot" || return 0
  expect_poll "the access-needed flyout offers its step" true tailscale_flyout_named RowAction tailscale-setup visible
  tailscale_flyout_take "tailscale-flyout-$mode-access-needed"

}
# Whether a menu of the flyout is open.
tailscale_flyout_menu_shown() { ipc smoke menus panel vgs.tailscale | py_reply 'import json,sys; print(str(any(m["opened"] for m in json.load(sys.stdin))).lower())'; }
# The open tooltip's text in the flyout, as JSON, else `closed`.
tailscale_flyout_tip() { ipc smoke itemValues panel vgs.tailscale Tooltip text,opened | py_reply 'import json,sys; print(next((json.dumps(v["text"]) for v in json.load(sys.stdin) if v["opened"]), "closed"))'; }
# tailscale_flyout_icon_tip LABEL WHAT: the pointer on the first shown
# IconButton labelled LABEL, held until its tooltip opens with LABEL. An
# icon button draws no text, so it is found by its label.
tailscale_flyout_icon_tip() { # LABEL WHAT
  local at x y
  park_pointer
  expect_poll "the tooltips close before $2" closed tailscale_flyout_tip
  at="$(centre_of "$(ipc smoke labelledGeometry panel vgs.tailscale IconButton "$1")")" && [[ $at != none ]] || { fail "$2 is not drawn"; return 1; }
  read -r x y <<<"$at"
  hover "$((x + 1))" "$y" && hover "$x" "$y" || { fail "the pointer did not reach $2"; return 1; }
  expect_poll "the pointer on $2 opens its tooltip" "\"$1\"" tailscale_flyout_tip
}
tailscale_flyout_open() { # LABEL
  ipc shell hide panel vgs.tailscale >/dev/null || true
  expect_poll "the Tailscale flyout is closed before $1" hidden tailscale_shot_panel
  click_centre "$(bar_key)" vgs.tailscale || { fail "the click on the Tailscale widget failed for $1"; return 1; }
  expect_poll "the Tailscale flyout opens for $1" shown tailscale_shot_panel
  park_pointer
}
# tailscale_flyout_bar_shot MODE NAME ICON SPINNING: the bar icon's
# tooltip under the pointer.
tailscale_flyout_bar_shot() { # MODE NAME ICON SPINNING
  expect_poll "the Tailscale icon reads $2" "$3" tailscale_flyout_bar iconName
  expect_poll "the Tailscale icon's spinner reads $2" "$4" tailscale_flyout_bar spinning
  hover_widget "the pointer rests on the Tailscale icon, $2" vgs.tailscale || return
  expect_poll "the Tailscale tooltip opens, $2" true tooltip_opened vgs.tailscale
  tailscale_flyout_take "tailscale-flyout-$1-bar-$2" posed
  park_pointer
  expect_poll "the Tailscale tooltip closes, $2" false tooltip_opened vgs.tailscale
}
scene_tailscale-flyout() { # MODE
  local mode="$1" dir="$sandbox/tailscale-flyout-shot" link="$devices_system_root/usr/bin/tailscale"
  devices_ready tailscale-flyout-shot || return 0
  device_reply tailscale 0 '1.104.1' --version
  mkdir -p -- "$dir"
  rm -f -- "${dir:?}/service-off"
  {
    printf '#!/usr/bin/env bash\nsaved=%q text=%q marker=%q\n' "$(sentinel_saved "$shim/tailscale")" "$(tailscale_fixture service-off.txt)" "$dir/service-off"
    cat <<'EOF'
if [[ "$*" == "status --json" && -e $marker ]]; then
  "$saved" "$@" >/dev/null 2>&1 || true
  cat -- "$text" >&2
  exit 1
fi
exec "$saved" "$@"
EOF
  } | sentinel_stand_over "$shim/tailscale"
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts.json)")" switch --list --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture suggest.txt)")" exit-node suggest
  device_reply tailscale 0 "$(id -un)" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  device_reply systemctl 0 loaded show --property=LoadState --value tailscaled.service
  shots_baseline_safety expect "the core's system steps resolve in the fakes' tree for the Tailscale flyout shots" prefixed devices_system_tree
  ln -sfn -- "$shim/tailscale" "$link"
  expect "Tailscale enables for its flyout shots" ok ipc shell setPluginEnabled vgs.tailscale true
  expect_poll "Tailscale's service is built for its flyout shots" True record_exists vgs.tailscale
  tree_rescan "the Tailscale flyout shots read the design's tailnet"
  expect_poll "Tailscale publishes the design's tailnet" '["running", "Connected through Stockholm, Sweden"]' tailscale_flyout_published
  expect_poll "Tailscale publishes the suggested exit node" '"Stockholm, Sweden"' tailscale_flyout_suggestion
  park_pointer

  tailscale_flyout_shots "$mode" "$dir"
  expect "the Tailscale flyout hides after its shots" ok ipc shell hide panel vgs.tailscale
  expect "Tailscale disables after its flyout shots" ok ipc shell setPluginEnabled vgs.tailscale false
  rm -f -- "${link:?}" "${dir:?}/service-off"
  sentinel_restore "$shim/tailscale"
  device_reply_clear tailscale
  device_reply_clear systemctl
  tree_rescan "a scan finds no Tailscale after its flyout shots"
}
# The Tailscale System Settings section, in the actual holder window:
# the v2 design's top, inline exit countries, network devices, sign-out
# question, peer DNS menu and end, signed out and service off, plus its
# missing-tool setup.
# Each capture records the published state, visible sections, focus and
# window scroll position in tailscale-section-states.tsv.
tailscale_section_named() { ipc smoke readMatchingDescendant window vgs.tailscale "$1" objectName "$2" "$3"; }
tailscale_section_take() { # MODE NAME CAPTION [posed]
  local values sections focus scroll
  # As take does, an unreadable state skips the shot and records it failed.
  values="$(ipc smoke statusValues vgs.tailscale)" \
    && sections="$(ipc smoke itemValues window vgs.tailscale Section 'title,visible')" \
    && focus="$(ipc smoke activeFocusItem window vgs.tailscale)" \
    && scroll="$(ipc smoke viewHolding window vgs.system "Check every")" \
    || { fail "shot tailscale-section-$1-$2 not taken: its state is unreadable"; return; }
  printf '%s\t%s\t%s\tstate=%s sections=%s focus=%s scroll=%s\n' "$1" "tailscale-section-$1-$2.png" "$3" "$values" "$sections" "$focus" "$scroll" >>"$SHOT_DIR/tailscale-section-states.tsv" \
    || { fail "shot tailscale-section-$1-$2 not taken: its tailscale-section-states.tsv line was not written"; return; }
  if [[ ${4:-} == posed ]]; then take_posed "tailscale-section-$1-$2"; else take "tailscale-section-$1-$2"; fi
}
# The shots of scene_tailscale-section, over its stand-in and its DIR of
# markers. A failed step stops them as one stops tailscale_shot_views.
tailscale_section_shots() { # MODE DIR
  local mode="$1" dir="$2"
  expect "the section window summons" ok ipc shell summon window vgs.system '{"pane":"vgs.tailscale"}'
  expect_poll "the section mounts the design tailnet" '["running", 2]' tailscale_shot_read
  tailscale_section_take "$mode" top "System Settings › Tailscale · Top"

  park_pointer
  click_in "window:System Settings" window vgs.tailscale IconButton "Sign out" || fail "the section's Sign out click failed"
  expect_poll "the section sign-out question opens" true tailscale_section_named Dialog tailscale-sign-out-prompt visible
  expect_poll "the question opens on Cancel" '["Button","Cancel"]' ipc smoke activeFocusItem window vgs.tailscale
  park_pointer
  tailscale_section_take "$mode" sign-out-confirm "System Settings › Tailscale · Sign-out confirmation" posed
  type_keys -k Return || fail "Cancel on the section question failed"
  expect_poll "Cancel closes the section question" false tailscale_section_named Dialog tailscale-sign-out-prompt visible

  local exit_y
  exit_y="$(ipc smoke revealScopedText window vgs.system Section "Exit node" TextField "")" || { fail "the section exit-node field is unreadable"; return; }
  [[ $exit_y =~ ^[0-9.]+$ ]] || { fail "the section exit-node field did not scroll: $exit_y"; return; }
  tailscale_section_take "$mode" exit-node "System Settings › Tailscale · Exit node overview"
  if tree_has shell/plugins/vgs.tailscale/ExitNodes.qml 'property bool inlineCountries'; then
    expect "Sweden scrolls into the section" shown tailscale_section_reveal "$disclosure_row" Sweden
    click_item "window:System Settings" window vgs.tailscale "$disclosure_row" Sweden || fail "Sweden's exit Disclosure click failed"
  else
    expect "Sweden scrolls into the earlier section" shown tailscale_section_reveal DeviceRow Sweden
    click_item "window:System Settings" window vgs.tailscale DeviceRow Sweden || fail "Sweden's exit country click failed"
  fi
  tailscale_section_take "$mode" country-cities "System Settings › Tailscale · Sweden expanded"
  # Network devices: pixel is the one device no exit node list repeats, so
  # revealing it scrolls the section's own rows into view.
  expect "the network devices scroll into the section" shown tailscale_section_reveal DeviceRow pixel
  park_pointer
  tailscale_section_take "$mode" network-devices "System Settings › Tailscale · Network devices"
  if ! tree_has shell/plugins/vgs.tailscale/ExitNodes.qml 'property bool inlineCountries'; then
    expect "the earlier section reveals its country Back control" shown tailscale_section_reveal IconButton Back
    click_in "window:System Settings" window vgs.tailscale IconButton Back || fail "the earlier section's Back click failed"
  fi
  expect "the section scrolls to its last setting" scrolled tailscale_shot_end
  tailscale_section_take "$mode" end "System Settings › Tailscale · End"
  if tree_has shell/plugins/vgs.tailscale/TailscaleBody.qml 'Copy DNS name'; then
    expect "gateway scrolls into the section" shown tailscale_section_reveal DeviceRow gateway
    click_item "window:System Settings" window vgs.tailscale DeviceRow gateway || fail "the section's gateway row click failed"
    expect "the menu shot keeps Updates in view" scrolled tailscale_shot_end
    type_keys -M shift -k F10 -m shift || fail "the section's gateway menu key failed"
    park_pointer
    tailscale_section_take "$mode" peer-menu "System Settings › Tailscale · Gateway Copy DNS name menu" posed
    type_keys -k Escape || fail "closing the gateway menu failed"
  fi

  device_reply tailscale 0 "$(<"$(tailscale_fixture logged-out.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts-signed-out.json)")" switch --list --json
  expect "the section reads signed out" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the section publishes signed out" '["signed-out", "Signed out"]' tailscale_flyout_published
  tailscale_section_top >/dev/null
  tailscale_section_take "$mode" signed-out "System Settings › Tailscale · Signed out"

  : >"$dir/service-off"
  device_reply systemctl 3 "" is-active --quiet tailscaled.service
  tree_rescan "the section shots probe the stopped service"
  expect "the section reads service off" ok ipc vgs.tailscale invoke refresh ""
  expect_poll "the section publishes service off" '["service-off", "The Tailscale service is off."]' tailscale_flyout_published
  expect_poll "the section offers Enable" enable tailscale_flyout_setup
  tailscale_section_top >/dev/null
  tailscale_section_take "$mode" service-off "System Settings › Tailscale · Service off"

}
tailscale_section_top() { ipc smoke scrollTo window vgs.system 0; }
tailscale_section_reveal() { # TYPE TEXT
  ipc smoke revealText window vgs.system "$1" "$2" | py_reply 'import sys; value=sys.stdin.read().strip(); print("shown" if value.replace(".", "", 1).isdigit() else value)'
}
scene_tailscale-section() { # MODE
  local mode="$1" dir="$sandbox/tailscale-section-shot" link="$devices_system_root/usr/bin/tailscale"
  devices_ready tailscale-section-shot || return 0
  device_reply tailscale 0 '1.104.1' --version
  mkdir -p -- "$dir"
  rm -f -- "${dir:?}/service-off"
  {
    printf '#!/usr/bin/env bash\nsaved=%q text=%q marker=%q\n' "$(sentinel_saved "$shim/tailscale")" "$(tailscale_fixture service-off.txt)" "$dir/service-off"
    cat <<'TSSECTION'
if [[ "$*" == "status --json" && -e $marker ]]; then
  "$saved" "$@" >/dev/null 2>&1 || true
  cat -- "$text" >&2
  exit 1
fi
exec "$saved" "$@"
TSSECTION
  } | sentinel_stand_over "$shim/tailscale"
  device_reply tailscale 0 "$(<"$(tailscale_fixture sheet.json)")" status --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture accounts.json)")" switch --list --json
  device_reply tailscale 0 "$(<"$(tailscale_fixture suggest.txt)")" exit-node suggest
  device_reply tailscale 0 "$(id -un)" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  device_reply systemctl 0 loaded show --property=LoadState --value tailscaled.service
  shots_baseline_safety expect "the section shots resolve system steps in the fakes' tree" prefixed devices_system_tree
  ln -sfn -- "$shim/tailscale" "$link"
  expect "Tailscale enables for its section shots" ok ipc shell setPluginEnabled vgs.tailscale true
  expect "System enables for the Tailscale section shots" ok ipc shell setPluginEnabled vgs.system true
  tree_rescan "the section shots read the design tailnet"
  expect_poll "the section shots read the running tailnet" '["running", "Connected through Stockholm, Sweden"]' tailscale_flyout_published
  tailscale_section_shots "$mode" "$dir"
  rm -f -- "${dir:?}/service-off" "${link:?}"
  sentinel_restore "$shim/tailscale"
  mv -- "$shim/tailscale" "$dir/hidden-tailscale"
  if [[ $(shell_resolves tailscale) != none ]]; then
    fail "the missing Tailscale scene found a command outside its stand-in"
  else
    ok "the missing Tailscale scene resolves no host command"
    tree_rescan "the section shots find Tailscale missing"
    expect_poll "the section publishes missing" '["missing", "Tailscale is not installed."]' tailscale_flyout_published
    tailscale_section_top >/dev/null
    tailscale_section_take "$mode" missing "System Settings › Tailscale · Not installed"
  fi
  mv -- "$dir/hidden-tailscale" "$shim/tailscale"
  expect "System closes after the section shots" ok ipc shell hide window vgs.system
  tailscale_shot_finish
  device_reply_clear systemctl
  tree_rescan "the section shots release their system-step fixtures"
}
# VPN reads the stand-in profiles of scripts/fixtures/vpn/ through the nmcli
# stand-in: Home tunnel connected with its server and address, Office VPN,
# Travel L2TP and Campus AnyConnect off, as the VGS-1937 v2 sheets draw
# them. A failed connect of Travel L2TP leaves it needing its password; a
# held connect of Office VPN shows the bar's spinner, and a later connect
# that NetworkManager answers with its VPN-service-not-found error, then a
# scan that finds the OpenVPN plugin gone, leave Office VPN needing the
# plugin, its switch disabled. The scanner reads the scene's own plugin
# directories (vpn_shot_scanner), so the host's installed plugins decide
# nothing. The bar strip
# shows the connected, the connecting and the warning icon; the flyout and
# the System Settings section show a profile expanded, the remove
# confirmation, the missing plugin and the no-profile state. Travel L2TP's
# switch opens the password prompt: in the flyout empty, with typed text
# and, after a password connect NetworkManager answers with Unknown
# reason, with its retry line; in the section, after a plain connect
# leaves it needing its password again. The section's end and every
# screen of the plugin's Settings page then show Connect automatically
# over two saved Wi-Fi profiles (vpn_shot_auto). Where the tree ships the kill
# switch (vpn_kill_shots), its row shows in each state, at the ends of
# the section and the flyout; a tree without it takes the same frames.
vpn_shot_home=9d76b882-ead1-4c49-8675-7be6431d5f71
vpn_shot_office=95ea5c2d-312f-4a84-8fd1-9ebc0a4a7581
vpn_shot_travel=5b1c0a9e-2f43-4d7a-9a51-0c3e6e1d2b84
# Lab tunnel's uuid, which the shots' profile list leaves out: the block
# holding for a profile no longer listed.
vpn_shot_unlisted=c41d7e02-58b3-4a6f-9e1d-3f2a0b8c7d65
vpn_shot_campus=2e8f4d1a-7c6b-4f3e-8a29-6d5b4c3a2f10
scene_vpn() { # MODE
  local fixtures="$repo/scripts/fixtures/vpn" scroll
  devices_ready vpn-shot || return 0
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  vpn_shot_scanner || { fail "the VPN shot's plugin directories could not be planted"; return; }
  devices_vpn_kill_tree needed
  expect "VPN enables for its shot" ok ipc shell setPluginEnabled vgs.vpn true
  tree_rescan "the VPN shot reads the nmcli stand-in"
  expect_poll "the OpenVPN plugin reads installed" present vpn_shot_openvpn
  expect_poll "VPN reads its stand-in profiles" '[["Home tunnel", "activated", "wireguard", "203.0.113.10:51820", "10.20.0.2", ""], ["Office VPN", "", "openvpn", "vpn.example.com", "", ""], ["Travel L2TP", "", "l2tp", "l2tp.example.net", "", ""], ["Campus AnyConnect", "", "openconnect", "vpn.example.edu", "", ""]]' vpn_shot_rows
  backend_widget_shots vpn "$1"

  device_reply nmcli 4 "$(<"$fixtures/up-secrets-password.txt")" connection up uuid "$vpn_shot_travel"
  expect "Travel L2TP is asked to connect" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_travel\"}"
  expect_poll "Travel L2TP needs its password" needs-password vpn_shot_failure "$vpn_shot_travel"
  expect_poll "the VPN widget warns" '["shield-alert", false]' vpn_shot_icon
  park_pointer
  take "vpn-$1-bar-alert"

  rm -f -- "${devices_dir:?}/vpn-shot-connect" "${devices_dir:?}/vpn-shot-connect.waiting"
  vpn_shot_held_reply vpn-shot-connect 0 "Connection successfully activated" connection up uuid "$vpn_shot_office"
  expect "Office VPN is asked to connect" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_office\"}"
  expect_poll "the VPN widget spins while Office VPN connects" '["shield", true]' vpn_shot_icon
  park_pointer
  take "vpn-$1-bar-connecting"
  : >"$devices_dir/vpn-shot-connect"
  expect_poll "the held connect ends with no problem line" '[null, ""]' vpn_shot_action

  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" true
  expect_poll "the flyout shows Home tunnel's address" '"10.20.0.2"' vpn_shot_read panel Label "vpn-address:$vpn_shot_home" text
  vpn_shot_check
  expect_poll "the flyout draws no Remove profile" false vpn_shot_read panel RowAction "vpn-remove:$vpn_shot_home" visible
  park_pointer
  take "vpn-$1-dropdown"
  vpn_shot_leak "$1"
  # Home tunnel's open row, with its leak check, would push Travel L2TP's
  # switch past the flyout's height.
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" false
  vpn_shot_dropdown_password "$1"
  expect "the VPN flyout hides" ok ipc shell hide panel vgs.vpn

  expect "System enables for the VPN shot" ok ipc shell setPluginEnabled vgs.system true
  expect "VPN's pane summons" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted" shown vpn_shot_shown
  vpn_shot_expand window "window:System Settings" "Office VPN" "$vpn_shot_office" true
  expect_poll "Office VPN ends its details with Remove profile" true vpn_shot_read window RowAction "vpn-remove:$vpn_shot_office" visible
  expect_poll "Office VPN offers its connection editor" true vpn_shot_read window RowAction "vpn-edit:$vpn_shot_office" visible
  park_pointer
  vpn_shot_record "vpn-$1-pane" "$1"
  take "vpn-$1-pane"
  click_item "window:System Settings" window vgs.vpn RowAction "Remove profile" || fail "the click on Remove profile failed"
  expect_poll "the remove confirmation shows" true vpn_shot_read window Dialog vpn-remove-confirm visible
  expect_poll "Cancel holds the focus" '["Button", "Cancel"]' vpn_shot_focus
  park_pointer
  vpn_shot_record "vpn-$1-pane-confirm" "$1"
  take_posed "vpn-$1-pane-confirm"
  click_item "window:System Settings" window vgs.vpn Button "Cancel" || fail "the click on Cancel failed"
  expect_poll "the remove confirmation closes" false vpn_shot_read window Dialog vpn-remove-confirm visible
  expect "no profile was removed" '[]' vpn_shot_deletes
  vpn_shot_pane_password "$1"
  vpn_shot_auto_plant || return
  scroll="$(vpn_shot_end)" || { fail "the VPN pane end is unreadable"; return; }
  case "$scroll" in
    moved) park_pointer; vpn_shot_record "vpn-$1-pane-end" "$1"; take "vpn-$1-pane-end" ;;
    fits) ok "the complete VPN pane fits its first frame" ;;
    *) fail "the VPN pane end is unreadable: $scroll" ;;
  esac
  vpn_shot_auto_page "$1"
  # A tree without the kill switch takes the setup frames at this step
  # too, the before side of their pair.
  if tree_has shell/plugins/vgs.vpn/VpnBody.qml "KillSwitch {"; then vpn_kill_shots "$1"; else vpn_kill_take setup "$1"; fi
  vpn_kill_problem_shots "$1"
  expect "VPN's pane summons again after the kill switch shots" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted again" shown vpn_shot_shown

  device_reply nmcli 4 "$(sed 's/NetworkManager\.vpnc/NetworkManager.openvpn/' "$fixtures/up-service-missing.txt")" connection up uuid "$vpn_shot_office"
  expect "Office VPN is asked to connect without its plugin" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_office\"}"
  expect_poll "Office VPN needs the OpenVPN plugin" plugin-needed vpn_shot_failure "$vpn_shot_office"
  # A declared OpenVPN profile's switch follows the scanner's reading of
  # the plugin, not the failure (VpnLogic.rowView).
  rm -f -- "$vpn_shot_plugins/lib/nm-openvpn-service.name"
  tree_rescan "a scan finds the OpenVPN plugin gone"
  expect_poll "the OpenVPN plugin reads missing" missing vpn_shot_openvpn
  expect_poll "Office VPN's switch says why it cannot connect" true vpn_shot_blocked window "$vpn_shot_office"
  expect "the VPN pane scrolls back to its Profiles heading" shown vpn_shot_top
  park_pointer
  vpn_shot_record "vpn-$1-pane-plugin" "$1"
  take "vpn-$1-pane-plugin"
  expect "the VPN System window closes" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" false
  vpn_shot_expand panel "" "Office VPN" "$vpn_shot_office" true
  expect_poll "the flyout's Office VPN switch says why it cannot connect" true vpn_shot_blocked panel "$vpn_shot_office"
  park_pointer
  take "vpn-$1-dropdown-plugin"
  expect "the VPN flyout hides" ok ipc shell hide panel vgs.vpn

  devices_vpn_kill_tree remove
  device_reply nmcli 0 "" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN reads no profile" ok ipc vgs.vpn invoke refresh ""
  expect_poll "VPN lists no profile" 0 vpn_shot_status count
  expect_poll "the gone profile takes its problem line" '[null, ""]' vpn_shot_action
  expect "VPN's pane summons with no profile" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "the pane shows the no-profile state" true vpn_shot_read window EmptyState vpn-empty visible
  expect_poll "the empty pane offers its connection editor" true vpn_shot_read window RowAction vpn-editor-add-empty visible
  expect_poll "the VPN widget hides with no profile" false ipc smoke readInstance "$(bar_key)" vgs.vpn visible
  park_pointer
  vpn_shot_record "vpn-$1-pane-empty" "$1"
  take "vpn-$1-pane-empty"
  expect "the VPN System window closes" ok ipc shell hide window vgs.system
  expect "VPN disables after its shot" ok ipc shell setPluginEnabled vgs.vpn false
  device_reply_clear nmcli
  cp -p -- "$vpn_shot_scan_kept" "$repo/bin/vgshell-scan"
  rm -rf -- "${vpn_shot_plugins:?}"
  tree_rescan "the scanner reads NetworkManager's plugin directories after the VPN shot"
}
# vpn_shot_scanner: the sandbox copy of the scanner reads the scene's
# plugin directories for NetworkManager's, as rows/vpn.sh's copy does,
# with the OpenVPN plugin's service file in them; the scene keeps the
# copy to put back.
vpn_shot_plugins="$sandbox/vpn-shot-plugins"
vpn_shot_scan_kept="$sandbox/vgshell-scan.vpn-shot-kept"
vpn_shot_scanner() {
  mkdir -p -- "$vpn_shot_plugins/lib" "$vpn_shot_plugins/etc" || return
  cp -p -- "$repo/bin/vgshell-scan" "$vpn_shot_scan_kept" || return
  python3 - "$repo/bin/vgshell-scan" "$vpn_shot_plugins" <<'PYVPNDIRS' || return
import pathlib, sys
path = pathlib.Path(sys.argv[1])
source = path.read_text()
old = 'NM_VPN_DIRECTORIES = ("/usr/lib/NetworkManager/VPN", "/etc/NetworkManager/VPN")'
assert source.count(old) == 1, old
root = pathlib.Path(sys.argv[2])
path.write_text(source.replace(old, "NM_VPN_DIRECTORIES = " + repr((str(root / "lib"), str(root / "etc")))))
PYVPNDIRS
  printf '[VPN Connection]\nname=openvpn\nservice=org.freedesktop.NetworkManager.openvpn\nprogram=/usr/lib/nm-openvpn-service\n' \
    >"$vpn_shot_plugins/lib/nm-openvpn-service.name"
}
# Nord's after-only picker shots use the real dialog and its shared Select
# keyboard paths. The public catalog is a recorded reply; no city is applied.
scene_vpn-nord() { # MODE
  local mode="$1" fixtures="$repo/scripts/fixtures/vpn" kept="$sandbox/vpn-nord-shot-curl" had=false python
  devices_ready vpn-nord-shot || return 0
  vpn_shot_plant nord || { fail "the Nord shot's profiles are unreadable"; return; }
  vpn_shot_scanner || { fail "the Nord shot's plugin directories could not be planted"; return; }
  devices_vpn_kill_tree needed
  python="$(command -v python3)" || return 1
  if [[ -e $shim/curl || -L $shim/curl ]]; then mv -T -- "$shim/curl" "$kept"; had=true; fi
  printf '#!/usr/bin/env bash\nexec %q %q curl %q "$@"\n' "$python" "$devices_fixtures/stand-in.py" "$devices_dir" >"$shim/curl"
  chmod 755 "$shim/curl"
  device_reply curl 0 "curl fixture" --version
  device_reply curl 0 "$(<"$fixtures/nord-countries.json")" -q --fail --silent --show-error --globoff --proto =https --connect-timeout 5 --max-time 10 --max-filesize 2097152 https://api.nordvpn.com/v1/servers/countries
  expect "VPN enables for the Nord picker shots" ok ipc shell setPluginEnabled vgs.vpn true
  expect "System enables for the Nord picker shots" ok ipc shell setPluginEnabled vgs.system true
  tree_rescan "the Nord picker shots read their command stand-ins"
  expect_poll "Nord's five saved profiles are available" 5 vpn_shot_status count
  expect "Lab tunnel is designated for Nord's picker shots" ok ipc vgs.vpn invoke nord "{\"kind\":\"profile\",\"uuid\":\"$vpn_shot_unlisted\"}"
  expect "System opens the real VPN section for Nord's picker" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "the Nord profile field shows Lab tunnel" '"Lab tunnel"' vpn_shot_read window Select vpn-nord-profile currentText
  ipc smoke revealText window vgs.system RowAction "Change location" >/dev/null || { fail "the Nord location action is unreadable"; return; }
  park_pointer
  vpn_shot_record "vpn-$mode-nord-profile" "$mode"
  take "vpn-$mode-nord-profile"
  click_item "window:System Settings" window vgs.vpn RowAction "Change location" || { fail "the Nord location action could not be pressed"; return; }
  expect_poll "Nord's real picker is open" true vpn_shot_read window Dialog vpn-nord-picker visible
  expect_poll "Nord's recorded catalog is ready" ready vpn_nord_shot_phase
  vpn_nord_shot_choose "$mode" country 228 country-list || return
  vpn_nord_shot_choose "$mode" region 44 region-list || return
  vpn_nord_shot_choose "$mode" city 8741960 "" || return
  expect_poll "the city choice is ready" true vpn_shot_read window NordSection vpn-nord-section ready
  park_pointer
  vpn_shot_record "vpn-$mode-nord-city" "$mode"
  take "vpn-$mode-nord-city"
  type_keys -k Escape || fail "closing the Nord picker by Escape failed"
  expect_poll "the Nord picker closes without applying a city" false vpn_shot_read window Dialog vpn-nord-picker visible
  expect "the Nord shot releases its profile designation" ok ipc vgs.vpn invoke nord '{"kind":"profile","uuid":""}'
  expect "System closes after the Nord shots" ok ipc shell hide window vgs.system
  expect "VPN disables after the Nord shots" ok ipc shell setPluginEnabled vgs.vpn false
  if [[ $had == true ]]; then mv -T -- "$kept" "$shim/curl"; else rm -f -- "$shim/curl"; fi
  device_reply_clear curl
  device_reply_clear nmcli
  cp -p -- "$vpn_shot_scan_kept" "$repo/bin/vgshell-scan"
  rm -rf -- "${vpn_shot_plugins:?}"
  tree_rescan "the scanner releases the Nord shot's plugin directories"
}
vpn_nord_shot_phase() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("nordState"); print(v.get("phase", "unpublished") if isinstance(v,dict) else "unpublished")'; }
# The shared field-scoped lookup adds the compositor's window origin and
# waits for the actual Select to report the pointer before one press.
vpn_nord_shot_press() { # NAME
  local field
  case "$1" in
    vpn-nord-country) field="Country" ;;
    vpn-nord-region) field="Region or state" ;;
    vpn-nord-city) field="City" ;;
    *) return 1 ;;
  esac
  click_item "scoped:System Settings" window vgs.vpn Field "$field" Select ""
}
vpn_nord_shot_choose() { # MODE FIELD ID LIST_SHOT
  local name="vpn-nord-$2" choice index label key keys=(-k Home)
  choice="$(vpn_shot_read window Select "$name" model | py_reply 'import json,sys; rows=json.load(sys.stdin); found=[(i,r["name"]) for i,r in enumerate(rows) if r["id"]==int(sys.argv[1])]; print(str(found[0][0])+"\n"+json.dumps(found[0][1]) if len(found)==1 else "absent")' "$3")" || return 1
  [[ $choice != absent ]] || { fail "Nord's $2 fixture choice is absent"; return 1; }
  index="${choice%%$'\n'*}" label="${choice#*$'\n'}"
  vpn_nord_shot_press "$name" || { fail "Nord's $2 field could not be pressed"; return 1; }
  expect_poll "Nord's $2 list opens" true vpn_shot_read window Select "$name" listOpen
  if [[ -n $4 ]]; then park_pointer; take "vpn-$1-nord-$4"; fi
  for ((key=0; key<index; key++)); do keys+=(-k Down); done
  keys+=(-k Return)
  type_keys "${keys[@]}" || { fail "Nord's $2 choice could not be typed"; return 1; }
  expect_poll "Nord's $2 field shows its chosen location" "$label" vpn_shot_read window Select "$name" currentText
}
# vpn_shot_openvpn: the OpenVPN plugin requirement's state as the scan
# read it.
vpn_shot_openvpn() { ipc shell listPlugins | py_reply 'import json,sys; print(next((r["state"] for p in json.load(sys.stdin)["plugins"] if p["id"] == "vgs.vpn" for r in p["requirements"] if r["name"] == "org.freedesktop.NetworkManager.openvpn"), "absent"))'; }
# Connect automatically's world: Fixture Wi-Fi, connected, from the
# fixtures' list, and Hotel Wi-Fi, saved and not connected, beside the
# four profiles. A tree that ships Trusted networks has Home tunnel chosen
# and Fixture Wi-Fi trusted, so nothing connects by itself; a tree
# without it takes the same frames at the same step.
vpn_shot_hotel=7a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d
vpn_shot_wifi=0f3e2d1c-4b5a-4968-8776-5a4b3c2d1e0f
vpn_shot_auto=false
tree_has shell/plugins/vgs.vpn/manifest.json '"trustedNetworks"' && vpn_shot_auto=true
vpn_shot_networks() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("networks"); print("unpublished" if v is None else json.dumps([r["name"] for r in v["rows"]]))'; }
# vpn_shot_auto_set JSON: the vgs.vpn row's keys, a null removing one.
vpn_shot_auto_set() { # JSON
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PYAUTO' || { fail "the VPN Connect automatically settings could not be written"; return 1; }
import json, os, sys
path, keys = sys.argv[1:]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r["id"] == "vgs.vpn"), None)
if row is None:
    row = {"id": "vgs.vpn"}
    rows.append(row)
for key, value in json.loads(keys).items():
    if value is None:
        row.pop(key, None)
    else:
        row[key] = value
with open(path + ".next", "w") as out:
    json.dump(config, out)
os.replace(path + ".next", path)
PYAUTO
  expect "VPN's Connect automatically settings reload" ok ipc shell reloadConfig
  expect_poll "the shell has read VPN's Connect automatically settings" true ipc smoke configSettled
}
# vpn_shot_auto_plant: the saved Wi-Fi profiles listed and, on a tree
# with Trusted networks, the settings read back in the shown section.
vpn_shot_auto_plant() {
  local list
  list="$(grep -E '^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect|Fixture Wi-Fi):' "$repo/scripts/fixtures/vpn/list.txt")" || { fail "the VPN stand-in list is unreadable"; return 1; }
  device_reply nmcli 0 "$list"$'\n'"Hotel Wi-Fi:$vpn_shot_hotel:802-11-wireless:" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN reads the saved Wi-Fi profiles" ok ipc vgs.vpn invoke refresh ""
  [[ $vpn_shot_auto == true ]] || return 0
  expect_poll "VPN lists Fixture Wi-Fi and Hotel Wi-Fi" '["Fixture Wi-Fi", "Hotel Wi-Fi"]' vpn_shot_networks
  vpn_shot_auto_set "{\"autoConnect\": \"$vpn_shot_home\", \"trustedNetworks\": [{\"name\": \"1\", \"network\": \"$vpn_shot_wifi\"}]}" || return 1
  expect_poll "Connect automatically shows Home tunnel" '"Home tunnel"' vpn_shot_read window Select vpn-auto-connect currentText
  expect_poll "Fixture Wi-Fi reads trusted" true vpn_shot_read window Switch "vpn-trusted:$vpn_shot_wifi" checked
  expect_poll "Hotel Wi-Fi reads not trusted" false vpn_shot_read window Switch "vpn-trusted:$vpn_shot_hotel" checked
}
# vpn_shot_auto_page MODE: every screen of the plugin's Settings page over
# that world, then the settings and the Wi-Fi profiles taken away again.
vpn_shot_auto_page() { # MODE
  expect "the VPN System window closes for the Settings page" ok ipc shell hide window vgs.system
  expect "the Settings window opens for the VPN page" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for the VPN page" 1 settings_count
  plugin_page_shots "$1" vgs.vpn "vpn-$1-settings" settings
  settings_close
  [[ $vpn_shot_auto == false ]] || vpn_shot_auto_set '{"autoConnect": null, "trustedNetworks": null}' || return
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  expect "VPN reads no saved Wi-Fi profile" ok ipc vgs.vpn invoke refresh ""
  [[ $vpn_shot_auto == false ]] || expect_poll "VPN lists no saved Wi-Fi profile" '[]' vpn_shot_networks
}
vpn_kill_state="$devices_vpn_kill_root/vpn/state"
# vpn_kill_status LINE: the line the vgs-kill-switch stand-in prints for
# `status`, as the root script's status verb does.
vpn_kill_status() { device_reply vgs-kill-switch 0 "$1" status; }
# vpn_kill_read KEY: a key of the published killSwitchState, as JSON.
vpn_kill_read() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("killSwitchState"); k=sys.argv[1]; print("unpublished" if v is None else json.dumps(v["status"]["state"] if k == "status" and v["status"] else v.get(k)))' "$1"; }
# vpn_kill_failed: whether the kill switch row carries its problem line.
vpn_kill_failed() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("killSwitchState") or {}; print(json.dumps(v.get("problem", "") != ""))'; }
# vpn_kill_file: the state file's bytes, or `absent`.
vpn_kill_file() { if [[ -f $vpn_kill_state ]]; then python3 -c 'import json,sys; print(json.dumps(open(sys.argv[1]).read()))' "$vpn_kill_state"; else echo absent; fi; }
vpn_kill_text() { python3 -c 'import json,sys; print(json.dumps("version=1\nmeant-on=%s\nkill-switch=%s\nportal-until=%s\n" % tuple(sys.argv[1:])))' "$@"; } # MEANT MODE PORTAL
# vpn_kill_take NAME MODE [ROW]: the end of the VPN section, revealed at
# its Updates field, and the end of the flyout, where the kill switch row
# sits. A tree without the row takes the same frames at the same step,
# so `setup` is a before and after pair; ROW `row` also holds the row
# drawn.
vpn_kill_take() { # NAME MODE [row]
  local scrolled
  expect "VPN's pane summons for the kill switch shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for the kill switch shot" shown vpn_shot_shown
  [[ ${3:-} != row ]] || expect_poll "the section draws the kill switch row" true vpn_shot_read window KillSwitch vpn-kill-switch visible
  scrolled="$(vpn_shot_end)" || { fail "the VPN pane end is unreadable"; return; }
  [[ $scrolled == moved || $scrolled == fits ]] || fail "the VPN pane end is unreadable: $scrolled"
  park_pointer
  vpn_shot_record "vpn-$2-pane-kill-$1" "$2"
  take "vpn-$2-pane-kill-$1"
  expect "the VPN System window closes after the kill switch shot" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  [[ ${3:-} != row ]] || expect_poll "the flyout draws the kill switch row" true vpn_shot_read panel KillSwitch vpn-kill-switch visible
  scrolled="$(ipc smoke scrollTo panel vgs.vpn 100000)" || { fail "the VPN flyout end is unreadable"; return; }
  [[ $scrolled == \[* ]] || fail "the VPN flyout end is unreadable: $scrolled"
  park_pointer
  take "vpn-$2-dropdown-kill-$1"
  expect "the VPN flyout hides after the kill switch shot" ok ipc shell hide panel vgs.vpn
}
# vpn_kill_shots MODE: the kill switch row with the step not set up, then
# set up and off, on, a failed status read, on with Allow local network,
# naming a profile the root half cannot use, on and naming a profile
# with no rule in place, and the block holding (vpn_kill_holding). The
# state file and the status line are planted; rows/vpn.sh holds the
# writes and the arm wait.
vpn_kill_shots() { # MODE
  expect_poll "the kill switch step reads not set up" '"setup"' vpn_kill_read step
  vpn_kill_take setup "$1" row

  devices_vpn_kill_tree ready
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  tree_rescan "a scan probes the kill switch step set up"
  expect_poll "the kill switch step reads set up" '"ready"' vpn_kill_read step
  expect_poll "no state file reads off" '"off"' vpn_kill_read mode
  vpn_kill_take off "$1" row

  vpn_kill_plant "$vpn_shot_home" block 1794203888 "state=passing reason=tunnel-up blocked=0 tunnel=wg-home profile=$vpn_shot_home peers=203.0.113.10:51820,[2001:db8::2]:51820" passing
  vpn_kill_take on "$1" row

  device_reply vgs-kill-switch 1 "" status
  expect "VPN reads a failed status read" ok ipc vgs.vpn invoke refresh ""
  expect_poll "the row reads the status unreachable" '"unreachable"' vpn_kill_read status
  vpn_kill_take unknown "$1" row

  vpn_kill_plant "$vpn_shot_home" block-lan 1794203888 "state=passing reason=tunnel-up blocked=0 tunnel=wg-home profile=$vpn_shot_home peers=203.0.113.10:51820,[2001:db8::2]:51820" passing
  vpn_kill_take lan "$1" row

  vpn_kill_plant "$vpn_shot_office" block 0 "state=unavailable reason=profile-not-wireguard blocked=12 tunnel= profile=$vpn_shot_office peers=" unavailable
  vpn_kill_take unsupported "$1" row

  vpn_kill_plant "$vpn_shot_home" block 0 "state=off reason=disarmed blocked=0 tunnel= profile= peers=" off
  vpn_kill_take disarmed "$1" row
  vpn_kill_holding "$1"
  devices_vpn_kill_tree needed
  tree_rescan "a scan probes the kill switch step not set up again"
  expect_poll "the kill switch step reads not set up again" '"setup"' vpn_kill_read step
}
# vpn_kill_holding MODE: the block holding for Home tunnel after
# NetworkManager dropped it: the file names it with the switch on, the
# stand-in lists it off and the status line says holding. A tree with the
# blocked-traffic notice draws it at the top of the section and the
# flyout, and its Turn VPN off clears the file's profile; on a tree whose
# off writes autoconnect no it then asks for the down, which finds
# nothing active (D135), and on an earlier tree it runs no nmcli. A tree
# without the notice takes the same frames, the before side of their
# pair. The kill switch row in that state follows, at the ends of
# the section and the flyout, the held row expanded (vpn_kill_heldrow),
# then the bar with no other alert, at rest
# and with its tooltip, and the plugin's Details page with its Connection
# reading. Travel L2TP's failure from the password shots is forgotten
# first, as an editor handoff forgets it, so no alert outranks the drop.
# Last, the block holding for a profile no longer listed.
vpn_kill_holding() { # MODE
  local list downs notice="" dot=""
  tree_has shell/plugins/vgs.vpn/VpnBody.qml 'objectName: "vpn-blocked"' && notice=vpn-blocked
  tree_has shell/plugins/vgs.vpn/Widget.qml "stateDot: widget.view.stateDot" && dot=danger
  expect "VPN forgets Travel L2TP's failure for the holding shots" ok ipc vgs.vpn invoke refresh "$vpn_shot_travel"
  expect_poll "Travel L2TP reads no failure" "" vpn_shot_failure "$vpn_shot_travel"
  list="$(grep -E '^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect):' "$repo/scripts/fixtures/vpn/list.txt" | sed "s/:$vpn_shot_home:wireguard:activated\$/:$vpn_shot_home:wireguard:/")" || { fail "the VPN stand-in list is unreadable"; return; }
  device_reply nmcli 0 "$list" -t -f NAME,UUID,TYPE,STATE connection show
  vpn_kill_plant "$vpn_shot_home" block 0 "state=holding reason=tunnel-down blocked=214 tunnel= profile=$vpn_shot_home peers=203.0.113.10:51820,[2001:db8::2]:51820" holding
  expect_poll "Home tunnel reads dropped" '"off"' vpn_shot_state "$vpn_shot_home"
  vpn_kill_top holding "$1" "$notice"
  vpn_kill_take holding-row "$1" row
  vpn_kill_heldrow "$1"

  expect_poll "the VPN widget shows no alert for the drop" '["shield-off", false]' vpn_shot_icon
  [[ -z $dot ]] || expect_poll "the VPN widget carries the danger dot" '"danger"' ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem stateDot
  park_pointer
  take "vpn-$1-bar-held"
  hover_widget "the pointer rests on the VPN widget while the block holds" vgs.vpn || return
  expect_poll "the VPN tooltip opens while the block holds" true tooltip_opened vgs.vpn
  take_posed "vpn-$1-bar-held-tooltip"
  park_pointer
  expect_poll "the VPN tooltip closes" false tooltip_opened vgs.vpn
  expect "Settings opens on VPN's page while the block holds" ok ipc shell summon window vgs.settings '{"plugin":"vgs.vpn"}'
  expect_poll "the VPN page is shown while the block holds" '"vgs.vpn"' settings_page
  page_details
  park_pointer
  take "vpn-$1-details-held"
  expect "the Settings window closes after the Details shot" ok ipc shell hide window vgs.settings
  if [[ -n $notice ]]; then
    downs="$(vpn_kill_downs)" || { fail "the nmcli stand-in's calls are unreadable"; return; }
    if tree_has shell/plugins/vgs.vpn/VpnLogic.js "function downOutcome"; then
      device_reply nmcli 0 "" connection modify uuid "$vpn_shot_home" connection.autoconnect no
      device_reply nmcli 10 "" connection down uuid "$vpn_shot_home"
      downs="$(python3 -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1]) + [["connection", "down", "uuid", sys.argv[2]]]))' "$downs" "$vpn_shot_home")"
    fi
    expect "Turn VPN off asks for the dropped profile's disconnect" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-down\",\"id\":\"$vpn_shot_home\"}"
    expect_poll "the disconnect clears the file's profile" "$(vpn_kill_text "" block 0)" vpn_kill_file
    expect_poll "the disconnect ends" null vpn_shot_in_flight
    expect "the disconnect of a dropped profile runs the downs its tree plans" "$downs" vpn_kill_downs
  fi
  vpn_kill_plant "$vpn_shot_unlisted" block 0 "state=holding reason=tunnel-down blocked=3 tunnel= profile=$vpn_shot_unlisted peers=203.0.113.10:51820,[2001:db8::2]:51820" holding
  vpn_kill_top unlisted "$1" "$notice"
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  expect "VPN reads Home tunnel connected after the holding shot" ok ipc vgs.vpn invoke refresh ""
  expect_poll "Home tunnel reads connected after the holding shot" '"activated"' vpn_shot_state "$vpn_shot_home"
}
# vpn_kill_heldrow MODE: Home tunnel's row expanded while the block holds
# for it, at the top of the section and the flyout, then collapsed again.
# A tree with Reconnect draws it in that row.
vpn_kill_heldrow() { # MODE
  local reconnect=false
  tree_has shell/plugins/vgs.vpn/ProfileRow.qml '"vpn-reconnect:"' && reconnect=true
  expect "VPN's pane summons for the held row shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for the held row shot" shown vpn_shot_shown
  vpn_shot_expand window "window:System Settings" "Home tunnel" "$vpn_shot_home" true || return
  [[ $reconnect == false ]] || expect_poll "the section's held row offers Reconnect" true vpn_shot_read window RowAction "vpn-reconnect:$vpn_shot_home" visible
  expect "the VPN pane shows its Profiles heading for the held row" shown vpn_shot_top
  park_pointer
  take "vpn-$1-pane-kill-heldrow"
  vpn_shot_expand window "window:System Settings" "Home tunnel" "$vpn_shot_home" false
  expect "the VPN System window closes after the held row shot" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout for the held row" shown vpn_shot_panel
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" true || return
  [[ $reconnect == false ]] || expect_poll "the flyout's held row offers Reconnect" true vpn_shot_read panel RowAction "vpn-reconnect:$vpn_shot_home" visible
  ipc smoke scrollTo panel vgs.vpn 0 >/dev/null || fail "the VPN flyout top is unreadable"
  park_pointer
  take "vpn-$1-dropdown-kill-heldrow"
  vpn_shot_expand panel "" "Home tunnel" "$vpn_shot_home" false
  expect "the VPN flyout hides after the held row shot" ok ipc shell hide panel vgs.vpn
}
vpn_kill_downs() { device_calls nmcli | py_reply 'import json,sys; print(json.dumps([c for c in json.load(sys.stdin) if c[:2] == ["connection", "down"]]))'; }
# vpn_kill_plant MEANT MODE PORTAL LINE STATE: the state file and the
# status line planted, read by the service until the row reads STATE.
vpn_kill_plant() { # MEANT MODE PORTAL LINE STATE
  vpn_kill_text "$1" "$2" "$3" | python3 -c 'import json,sys; open(sys.argv[1], "w").write(json.load(sys.stdin))' "$vpn_kill_state"
  vpn_kill_status "$4"
  expect "VPN reads the planted kill switch" ok ipc vgs.vpn invoke refresh ""
  expect_poll "the row reads mode $2" "\"$2\"" vpn_kill_read mode
  expect_poll "the row reads the table $5" "\"$5\"" vpn_kill_read status
}
# vpn_kill_problem_shots MODE: the profiles with the switch on, where a
# profile that is not WireGuard says why it cannot connect, and the
# problem line a connect behind the kill switch leaves, at the top of the
# section and the flyout, at one step on every tree: Home tunnel off and
# the step's world set up. With every
# status read failing, a tree with the kill switch says it could not
# check; with the table never arming and the rollback's write refused, by
# a state directory made read-only once the connect's write landed, it
# says it could not clear the profile; with the units disabled while it
# waits, the fresh probe reads the step needed and the line points to Set
# up. With Home tunnel meant on and off, the switch turned on with the
# table never arming leaves the switch's own failure line on the row. A
# tree without it connects through the nmcli stand-in, which then lists
# Home tunnel connected, the before side of each pair.
vpn_kill_problem_shots() { # MODE
  local kill=false arm=false list unit
  tree_has shell/plugins/vgs.vpn/VpnBody.qml "KillSwitch {" && kill=true
  tree_has shell/plugins/vgs.vpn/VpnLogic.js "function switchArm(" && arm=true
  list="$(grep -E '^(Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect):' "$repo/scripts/fixtures/vpn/list.txt" | sed "s/:$vpn_shot_home:wireguard:activated\$/:$vpn_shot_home:wireguard:/")" || { fail "the VPN stand-in list is unreadable"; return; }
  device_reply nmcli 0 "Connection successfully activated" connection up uuid "$vpn_shot_home"
  devices_vpn_kill_tree ready
  tree_rescan "a scan probes the kill switch step for the problem shots"
  [[ $kill == false ]] || expect_poll "the kill switch step reads set up for the problem shots" '"ready"' vpn_kill_read step
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  vpn_kill_home_off "the WireGuard-only shot" "$list"
  [[ $kill == false ]] || expect_poll "the row reads the switch on" '"block"' vpn_kill_read mode
  vpn_kill_top wireguard-only "$1"

  vpn_kill_home_off "the no-status-read connect" "$list"
  device_reply vgs-kill-switch 1 "" status
  expect "Home tunnel is asked to connect with no status read" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "the connect with no status read ends" null vpn_shot_in_flight
  vpn_kill_home_connected "$kill"
  vpn_kill_top unchecked "$1"

  vpn_kill_home_off "the no-rule connect" "$list"
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  expect "Home tunnel is asked to connect with no rule arming" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_home\"}"
  if [[ $kill == true ]]; then
    expect_poll "the connect's write names Home tunnel" "$(vpn_kill_text "$vpn_shot_home" block 0)" vpn_kill_file
    chmod 0555 -- "$devices_vpn_kill_root/vpn"
  fi
  expect_poll "the connect with no rule arming ends" null vpn_shot_in_flight
  chmod 0755 -- "$devices_vpn_kill_root/vpn"
  vpn_kill_home_connected "$kill"
  vpn_kill_top unrestored "$1"
  # After the next poll the row makes no second claim: Home tunnel is not
  # connected, so it draws no line, neither a hint nor a danger line.
  if [[ $kill == true ]]; then
    expect "VPN's pane summons to read the row after a poll" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
    expect_poll "VPN's pane is mounted to read the row" shown vpn_shot_shown
    expect_poll "the grace after the rollback ends" false vpn_kill_read settling
    expect_poll "after a poll the row draws no line beside the problem" '["", ""]' vpn_kill_lines window
    expect "the VPN System window closes after the row read" ok ipc shell hide window vgs.system
  fi

  # The switch turned on with Home tunnel meant on and off, and the table
  # never arming, as when the sync service cannot start: a tree with the
  # switch's arm wait draws the failure under the switch once the wait
  # ends; an earlier tree draws the row with no line at the same step.
  if [[ $kill == true ]]; then
    vpn_kill_text "$vpn_shot_home" off 0 | python3 -c 'import json,sys; open(sys.argv[1], "w").write(json.load(sys.stdin))' "$vpn_kill_state"
    vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
    expect "VPN reads Home tunnel meant on with the switch off" ok ipc vgs.vpn invoke refresh ""
    expect_poll "the row reads the switch off before the failed arm" '"off"' vpn_kill_read mode
    expect "the switch's IPC turns the kill switch on with no table arming" ok ipc vgs.vpn invoke kill-switch block
    expect_poll "the switch's write names Home tunnel with the switch on" "$(vpn_kill_text "$vpn_shot_home" block 0)" vpn_kill_file
    expect_poll "the switch's change ends" false vpn_kill_read busy
    [[ $arm == false ]] || expect_poll "the row reads the failed arm" true vpn_kill_failed
    vpn_kill_take unarmed "$1" row
  else
    vpn_kill_take unarmed "$1"
  fi

  vpn_kill_home_off "the units' failure" "$list"
  expect "Home tunnel is asked to connect while the units fail" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_home\"}"
  if [[ $kill == true ]]; then
    expect_poll "the connect's write names Home tunnel before the units fail" "$(vpn_kill_text "$vpn_shot_home" block 0)" vpn_kill_file
    for unit in vgs-kill-switch.path vgs-kill-switch-status.socket vgs-kill-switch.service; do
      device_reply systemctl 1 "" is-enabled --quiet "$unit"
    done
  fi
  expect_poll "the connect while the units fail ends" null vpn_shot_in_flight
  [[ $kill == false ]] || expect_poll "the fresh probe reads the step needed" '"setup"' vpn_kill_read step
  vpn_kill_home_connected "$kill"
  vpn_kill_top again "$1"

  vpn_shot_plant || fail "the VPN stand-in profiles are unreadable"
  expect "VPN reads Home tunnel connected again" ok ipc vgs.vpn invoke refresh ""
  devices_vpn_kill_tree needed
  tree_rescan "a scan probes the kill switch step after the problem shots"
}
# vpn_kill_home_off LABEL LIST: the state file on with no profile named,
# and LIST, the stand-in profiles with Home tunnel off, read.
vpn_kill_home_off() { # LABEL LIST
  vpn_kill_text "" block 0 | python3 -c 'import json,sys; open(sys.argv[1], "w").write(json.load(sys.stdin))' "$vpn_kill_state"
  device_reply nmcli 0 "$2" -t -f NAME,UUID,TYPE,STATE connection show
  expect "VPN reads Home tunnel off for $1" ok ipc vgs.vpn invoke refresh ""
  expect_poll "Home tunnel reads off for $1" '"off"' vpn_shot_state "$vpn_shot_home"
}
# vpn_kill_home_connected KILL: on a tree without the kill switch, where
# the connect ran, the stand-in lists Home tunnel connected, as
# NetworkManager would after it.
vpn_kill_home_connected() { # KILL
  [[ $1 == false ]] || return 0
  vpn_shot_plant || { fail "the VPN stand-in profiles are unreadable"; return; }
  expect "VPN reads Home tunnel connected after the connect" ok ipc vgs.vpn invoke refresh ""
  expect_poll "Home tunnel reads connected after the connect" '"activated"' vpn_shot_state "$vpn_shot_home"
}
# vpn_kill_lines HOST: the kill switch row's hint and danger line as drawn.
vpn_kill_lines() { # HOST
  local hint error
  hint="$(vpn_shot_read "$1" Field vpn-kill-switch-field hint)" || return 1
  error="$(vpn_shot_read "$1" Field vpn-kill-switch-field error)" || return 1
  printf '[%s, %s]\n' "$hint" "$error"
}
# vpn_kill_top NAME MODE: the top of the VPN section, revealed at its
# Profiles heading, and of the flyout, where the problem line sits.
# vpn_kill_top NAME MODE [NOTICE]: the top of the section and the flyout;
# NOTICE names a Callout each must draw.
vpn_kill_top() { # NAME MODE [NOTICE]
  expect "VPN's pane summons for the problem shot" ok ipc shell summon window vgs.system '{"pane":"vgs.vpn"}'
  expect_poll "VPN's pane is mounted for the problem shot" shown vpn_shot_shown
  expect "the VPN pane shows its Profiles heading" shown vpn_shot_top
  [[ -z ${3:-} ]] || expect_poll "the section draws $3" true vpn_shot_read window Callout "$3" visible
  park_pointer
  vpn_shot_record "vpn-$2-pane-kill-$1" "$2"
  take "vpn-$2-pane-kill-$1"
  expect "the VPN System window closes after the problem shot" ok ipc shell hide window vgs.system
  click_centre "$(bar_key)" vgs.vpn || fail "the click on the VPN widget failed"
  expect_poll "the VPN widget opens its flyout" shown vpn_shot_panel
  ipc smoke scrollTo panel vgs.vpn 0 >/dev/null || fail "the VPN flyout top is unreadable"
  [[ -z ${3:-} ]] || expect_poll "the flyout draws $3" true vpn_shot_read panel Callout "$3" visible
  park_pointer
  take "vpn-$2-dropdown-kill-$1"
  expect "the VPN flyout hides after the problem shot" ok ipc shell hide panel vgs.vpn
}
vpn_shot_state() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {"rows": []}; s=next((r["state"] for r in v["rows"] if r["uuid"] == sys.argv[1]), None); print(json.dumps(None if s is None else s or "off"))' "$1"; }
vpn_shot_in_flight() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; print(json.dumps((json.load(sys.stdin).get("profiles") or {}).get("action")))'; }
# vpn_shot_dropdown_password MODE: in the open flyout, Travel L2TP's
# switch opens the password prompt over the flyout's Pane; its field
# empty, then holding typed text, then, after a password connect the
# stand-in answers with Unknown reason, the prompt opened again with its
# retry line. Escape closes it.
vpn_shot_dropdown_password() { # MODE
  vpn_shot_switch "$vpn_shot_travel" || { fail "the click on Travel L2TP's flyout switch failed"; return; }
  expect_poll "the switch opens the password prompt in the flyout" true vpn_shot_read panel ConnectPrompt vpn-connect-prompt visible
  expect_poll "the flyout prompt's field holds the keys" true vpn_shot_read panel TextField vpn-password activeFocus
  park_pointer
  take_posed "vpn-$1-dropdown-password"
  type_keys vpn-shot-typed
  expect_poll "the flyout prompt's field takes the typed text" 14 vpn_shot_read panel TextField vpn-password length
  park_pointer
  take_posed "vpn-$1-dropdown-password-typed"
  device_reply nmcli 4 "$(<"$repo/scripts/fixtures/vpn/up-failed.txt")" connection up uuid "$vpn_shot_travel" passwd-file /dev/stdin
  type_keys -k Return
  expect_poll "the failed password connect leaves Travel L2TP asking again" password-tried vpn_shot_failure "$vpn_shot_travel"
  expect_poll "the failed password connect opens the prompt again" true vpn_shot_read panel ConnectPrompt vpn-connect-prompt visible
  expect "the reopened prompt shows its retry line" true vpn_shot_read panel Label vpn-password-retry visible
  expect_poll "the reopened prompt's field holds the keys" true vpn_shot_read panel TextField vpn-password activeFocus
  park_pointer
  take_posed "vpn-$1-dropdown-password-retry"
  type_keys -k Escape
  expect_poll "Escape closes the flyout prompt" false vpn_shot_read panel ConnectPrompt vpn-connect-prompt visible
}
# vpn_shot_pane_password MODE: a plain connect leaves Travel L2TP needing
# its password again, and its section switch opens the prompt beside it.
vpn_shot_pane_password() { # MODE
  device_reply nmcli 4 "$(<"$repo/scripts/fixtures/vpn/up-secrets-password.txt")" connection up uuid "$vpn_shot_travel"
  expect "Travel L2TP is asked to connect again" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-up\",\"id\":\"$vpn_shot_travel\"}"
  expect_poll "Travel L2TP needs its password again" needs-password vpn_shot_failure "$vpn_shot_travel"
  click_item "scoped:System Settings" window vgs.vpn ProfileRow "Travel L2TP" Switch "" || { fail "the click on Travel L2TP's section switch failed"; return; }
  expect_poll "the switch opens the password prompt in the section" true vpn_shot_read window ConnectPrompt vpn-connect-prompt visible
  expect_poll "the section prompt's field holds the keys" true vpn_shot_read window TextField vpn-password activeFocus
  park_pointer
  take_posed "vpn-$1-pane-password"
  type_keys -k Escape
  expect_poll "Escape closes the section prompt" false vpn_shot_read window ConnectPrompt vpn-connect-prompt visible
}
# vpn_shot_switch UUID: one click on the centre of profile UUID's switch
# in the open flyout, found by its objectName, which the probe reads in
# output coordinates for the flyout's popup.
vpn_shot_switch() { # UUID
  local rect x y
  rect="$(ipc smoke descendantGeometry panel vgs.vpn | py_reply 'import json,sys; r=[i["box"] for i in json.load(sys.stdin) if i["name"] == sys.argv[1] and i["visible"]]; print(json.dumps(r[0]) if r else "absent")' "vpn-profile-toggle:$1")" || return 1
  [[ $rect == \[* ]] || { echo "vpn_shot_switch: no switch for $1: $rect" >&2; return 1; }
  read -r x y < <(centre_of "$rect") || return 1
  [[ $x != none ]] || return 1
  hover "$((x + 1))" "$y" && click "$x" "$y"
}
# vpn_shot_plant: the list, the one detail read of the four profiles in the
# sorted uuid order the service asks for, and Home tunnel's address, from
# the fixtures.
vpn_shot_plant() { # [nord]: also include Lab tunnel's single-peer profile
  local fixtures="$repo/scripts/fixtures/vpn" list details uuid argv=() names='Home tunnel|Office VPN|Travel L2TP|Campus AnyConnect'
  [[ ${1:-} != nord ]] || names+='|Lab tunnel'
  list="$(grep -E "^($names):" "$fixtures/list.txt")" || return 1
  device_reply nmcli 0 "$list" -t -f NAME,UUID,TYPE,STATE connection show
  local uuids=("$vpn_shot_home" "$vpn_shot_office" "$vpn_shot_travel" "$vpn_shot_campus")
  [[ ${1:-} != nord ]] || uuids+=("$vpn_shot_unlisted")
  for uuid in $(printf '%s\n' "${uuids[@]}" | sort); do argv+=(uuid "$uuid"); done
  details="$(python3 - "$fixtures/details.txt" "${argv[@]}" <<'PY'
import sys
blocks = {}
for block in open(sys.argv[1]).read().strip().split("\n\n"):
    blocks[block.split("\n", 1)[0].split(":", 1)[1]] = block
wanted = sys.argv[3::2]
missing = [uuid for uuid in wanted if uuid not in blocks]
if missing: sys.exit("vpn-shot: details missing " + " ".join(missing))
print("\n\n".join(blocks[uuid] for uuid in wanted))
PY
)" || return 1
  device_reply nmcli 0 "$details" -t -f connection.uuid,vpn.service-type,vpn.data,wireguard.peers connection show "${argv[@]}"
  device_reply nmcli 0 "$(<"$fixtures/address.txt")" -t -f GENERAL.STATE,IP4.ADDRESS connection show uuid "$vpn_shot_home"
}
# vpn_shot_check: where the tree ships the leak check, Home tunnel's
# Check over the readings of scripts/fixtures/vpn/: its interface from the
# nmcli stand-in, the kill switch's status line, off, from its stand-in,
# a route of each family from replies planted on the ip stand-in, and
# systemd-resolved's settings and the provider's answer from stand-ins
# this scene writes into the shim directory (vpn_shot_readers), so no
# reading reaches the host and no request leaves it. vpn_shot_leak
# removes them.
vpn_shot_check() {
  tree_has shell/plugins/vgs.vpn/VpnLogic.js '"profile-check"' || return 0
  local name
  for name in varlinkctl curl.row; do
    [[ ! -e $shim/$name ]] || { fail "the VPN check's $name stand-in would replace one already in the shim directory"; return 1; }
  done
  device_reply nmcli 0 "$(<"$repo/scripts/fixtures/vpn/link.txt")" -t -f GENERAL.STATE,GENERAL.IP-IFACE connection show uuid "$vpn_shot_home"
  vpn_kill_status "state=off reason=disarmed blocked=0 tunnel= profile= peers="
  vpn_shot_readers route-none.txt dns-tunnel.json
  expect "Home tunnel's Check starts" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-check\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "Home tunnel's check shows its public address" '"198.51.100.7"' vpn_shot_read panel Label "vpn-public:$vpn_shot_home" text
  expect_poll "Home tunnel's check shows DNS in the VPN" '"In the VPN"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
  expect_poll "Home tunnel's check draws no kill switch line while it is off" false vpn_shot_read panel Label "vpn-check-kill:$vpn_shot_home" visible
}
# vpn_shot_readers IPV6 DNS: the ip stand-in's two route answers, IPv4
# through the tunnel and IPv6 from fixture IPV6 (route-none.txt, no route:
# exit 2 with its RTNETLINK line on stderr, the only form routeRead in
# VpnLogic.js reads as no route; or a route's JSON), and the varlinkctl
# and curl stand-ins: DNS from fixture DNS and the provider's answer, each
# call to curl marked in $devices_dir/vpn-shot-curl.
vpn_shot_readers() { # IPV6 DNS
  local fixtures="$repo/scripts/fixtures/vpn"
  device_reply ip 0 "$(<"$fixtures/route-tunnel.json")" -j -4 route get 192.0.2.1
  if [[ $1 == route-none.txt ]]; then device_reply --stderr "$(<"$fixtures/$1")" ip 2 "" -j -6 route get 2001:db8::1
  else device_reply ip 0 "$(<"$fixtures/$1")" -j -6 route get 2001:db8::1; fi
  cat >"$shim/varlinkctl" <<SH
#!/usr/bin/env bash
[[ "\$*" == "--json=short call /run/systemd/resolve/io.systemd.Resolve io.systemd.Resolve.DumpDNSConfiguration {}" ]] && exec cat -- $(printf %q "$fixtures/$2")
echo "vpn-shot: varlinkctl refused \$*" >&2
exit 70
SH
  cat >"$shim/curl.row" <<SH
#!/usr/bin/env bash
: >>$(printf %q "$devices_dir/vpn-shot-curl")
[[ "\${!#}" == https://api.nordvpn.com./v1/helpers/ips/insights ]] && exec cat -- $(printf %q "$fixtures/insights.json")
echo "vpn-shot: curl refused \$*" >&2
exit 70
SH
  chmod 755 "$shim/varlinkctl" "$shim/curl.row"
}
# vpn_shot_leak MODE: where the tree ships the leak check, Home tunnel's
# Check again over an IPv6 route out of the Wi-Fi and the Wi-Fi holding the
# DNS default route beside a tunnel with no DNS server
# (dns-wifi-route.json): IPv6 and DNS leak, and the provider is not asked,
# so the public address reads Not checked with its reason; then over a
# resolv.conf systemd-resolved does not manage.
# The flyout scrolls so the lines and Check show, Check near its bottom.
vpn_shot_leak() { # MODE
  tree_has shell/plugins/vgs.vpn/VpnLogic.js '"profile-check"' || return 0
  local revealed height
  rm -f -- "${devices_dir:?}/vpn-shot-curl"
  vpn_shot_readers route-wlan0.json dns-wifi-route.json
  expect "Home tunnel's Check starts over the leaking readings" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-check\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "Home tunnel's check shows the DNS leak" '"Leaks"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
  expect_poll "Home tunnel's check shows the IPv6 leak" '"Leaks"' vpn_shot_read panel Label "vpn-ipv6:$vpn_shot_home" text
  expect_poll "Home tunnel's check does not ask for the public address" '"Not checked"' vpn_shot_read panel Label "vpn-public:$vpn_shot_home" text
  expect "the check asked no outside service while lookups can leave" absent vpn_shot_curl_called
  revealed="$(ipc smoke revealText panel vgs.vpn RowAction Check)" || { fail "the VPN flyout's Check is unreadable"; return; }
  height="$(ipc smoke scrollTo panel vgs.vpn "$revealed" | py_reply 'import json,sys; v=json.load(sys.stdin); print(int(v[2]) if type(v) is list and len(v) == 3 else "unreadable")')"
  if [[ $revealed =~ ^[0-9.]+$ && $height =~ ^[0-9]+$ ]]; then
    ipc smoke scrollTo panel vgs.vpn "$(awk -v top="$revealed" -v view="$height" 'BEGIN { y = top - 0.52 * view; print (y < 0 ? 0 : int(y + 0.5)) }')" >/dev/null \
      || fail "the VPN flyout does not scroll to Check"
  else
    fail "the VPN flyout's scroll is unreadable: revealed=$revealed height=$height"
  fi
  expect_poll "the flyout shows Check" true vpn_shot_read panel RowAction "vpn-check-run:$vpn_shot_home" visible
  park_pointer
  take "vpn-$1-dropdown-leak"
  # Over a resolver file systemd-resolved does not manage, both listed
  # servers and resolved's scopes use the tunnel.
  vpn_shot_readers route-none.txt dns-foreign.json
  if tree_has shell/plugins/vgs.vpn/VpnLogic.js 'function dnsServerRoutes('; then
    device_reply ip 0 "$(<"$repo/scripts/fixtures/vpn/route-tunnel.json")" -j -4 route get 10.20.0.1
    device_reply ip 0 "$(<"$repo/scripts/fixtures/vpn/route-tunnel.json")" -j -6 route get 2001:db8::53
  fi
  expect "Home tunnel's Check starts over a resolv.conf resolved does not manage" ok ipc vgs.vpn invoke action "{\"kind\":\"profile-check\",\"id\":\"$vpn_shot_home\"}"
  expect_poll "Home tunnel's check shows IPv6 not used" '"Not used"' vpn_shot_read panel Label "vpn-ipv6:$vpn_shot_home" text
  if tree_has shell/plugins/vgs.vpn/VpnLogic.js 'function dnsServerRoutes('; then
    expect_poll "Home tunnel's check shows DNS in the VPN with listed servers" '"In the VPN"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
    expect_poll "Home tunnel's check shows the exit location" '"Amsterdam, Netherlands"' vpn_shot_read panel Label "vpn-place:$vpn_shot_home" text
    expect "the check asked the VPN provider for the exit location" called vpn_shot_curl_called
  else
    expect_poll "Home tunnel's check could not check DNS" '"Could not check"' vpn_shot_read panel Label "vpn-dns:$vpn_shot_home" text
    expect "the check asked no outside service while lookups are unknown" absent vpn_shot_curl_called
  fi
  expect_poll "the flyout shows Check" true vpn_shot_read panel RowAction "vpn-check-run:$vpn_shot_home" visible
  park_pointer
  take "vpn-$1-dropdown-dns-foreign"
  ipc smoke scrollTo panel vgs.vpn 0 >/dev/null || fail "the VPN flyout top is unreadable"
  device_reply_clear ip
  rm -f -- "${shim:?}/varlinkctl" "${shim:?}/curl.row" "${devices_dir:?}/vpn-shot-curl"
}
vpn_shot_curl_called() { [[ -e $devices_dir/vpn-shot-curl ]] && echo called || echo absent; }
# vpn_shot_held_reply MARKER STATUS STDOUT ARGV...: device_reply whose
# answer waits for STATE/MARKER (stand-in.py's "wait"), so the call stays
# in flight until the scene writes the marker.
vpn_shot_held_reply() {
  python3 - "$devices_dir/replies/nmcli.json" "$@" <<'PY'
import json, os, sys
path, marker, status, stdout, argv = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5:]
rows = json.load(open(path)) if os.path.exists(path) else []
rows = [row for row in rows if row["argv"] != argv]
rows.append({"argv": argv, "stdout": stdout + "\n", "status": status, "wait": marker})
with open(path + ".next", "w") as out:
    json.dump(rows, out)
os.replace(path + ".next", path)
PY
}
# vpn_shot_expand HOST LOOKUP_SURFACE NAME UUID OPEN: the profile row NAME
# clicked until its Disclosure reads OPEN; a row already there is left.
vpn_shot_expand() {
  local lookup=("$1" vgs.vpn "$disclosure_row" "$3")
  [[ -n $2 ]] && lookup=("$2" "${lookup[@]}")
  [[ $(vpn_shot_read "$1" ProfileRow "vpn-profile:$4" expanded) == "$5" ]] && return 0
  click_item "${lookup[@]}" || { fail "the click on $3 failed"; return 1; }
  expect_poll "$3 reads expanded=$5" "$5" vpn_shot_read "$1" ProfileRow "vpn-profile:$4" expanded
}
vpn_shot_read() { ipc smoke readMatchingDescendant "$1" vgs.vpn "$2" objectName "$3" "$4"; } # HOST TYPE NAME PROPERTY
vpn_shot_blocked() { vpn_shot_read "$1" Switch "vpn-profile-toggle:$2" disabledReason | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin) != ""))'; } # HOST UUID
vpn_shot_status() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles"); print("unpublished" if v is None else json.dumps(v[sys.argv[1]]))' "$1"; }
# Record the published state beside every section crop, including its end,
# so a sheet's caption reads the state this run actually drew.
vpn_shot_record() { # NAME MODE
  local state
  state="$(ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin),sort_keys=True,separators=(",",":")))')" || { fail "the VPN shot state is unreadable"; return 1; }
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$capture_source" "$state" >>"$SHOT_DIR/vpn-states.tsv"
}
vpn_shot_rows() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles"); print("unpublished" if v is None else json.dumps([[r["name"], r["state"], r["service"] or r["type"], r["server"], r["address"], r["failure"]] for r in v["rows"]]))'; }
vpn_shot_failure() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {"rows": []}; print(next((r["failure"] for r in v["rows"] if r["uuid"] == sys.argv[1]), "absent"))' "$1"; }
vpn_shot_action() { ipc smoke statusValues vgs.vpn | py_reply 'import json,sys; v=json.load(sys.stdin).get("profiles") or {}; print(json.dumps([v.get("action"), v.get("problem")]))'; }
vpn_shot_icon() {
  local icon spinning
  icon="$(ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem iconName)" || return 1
  spinning="$(ipc smoke readDescendant "$(bar_key)" vgs.vpn BarItem spinning)" || return 1
  printf '[%s, %s]\n' "$icon" "$spinning"
}
vpn_shot_focus() { ipc smoke activeFocusItem window vgs.vpn | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)))'; }
vpn_shot_deletes() { device_calls nmcli | py_reply 'import json,sys; print(json.dumps([c for c in json.load(sys.stdin) if c[:2] == ["connection", "delete"]]))'; }
vpn_shot_top() { ipc smoke revealText window vgs.system SectionHeader "Profiles" | py_reply 'import json,sys; value=json.load(sys.stdin); print("shown" if type(value) in (int,float) else value)'; }
vpn_shot_end() { ipc smoke revealText window vgs.system Field "Check every" | py_reply 'import json,sys; value=json.load(sys.stdin); print(("moved" if value > 0 else "fits") if type(value) in (int,float) else value)'; }
vpn_shot_panel() {
  local box
  box="$(ipc smoke instanceGeometry panel vgs.vpn)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
vpn_shot_shown() {
  local box
  box="$(ipc smoke instanceGeometry window vgs.vpn)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
# The VPN flyout while Tailscale's access step is offered: no operator, so
# the core's tailscale-operator step reads needed through the stand-in
# linked into the fakes' system tree, as rows/vpn.sh links it. A tree whose
# flyout hands its header switch the unlock step (Panel.qml's
# switchUnlock) is held to the reason's tooltip and the mark's focus; an
# older tree, whose switch and Sign in are plainly disabled, takes the
# same shots in the same poses and logs what it reads instead.
scene_vpn-locked() { backend_locked_shots "$1" vgs.vpn VpnBody vpn; }
scene_tailscale-locked() { backend_locked_shots "$1" vgs.tailscale TailscaleBody tailscale; }
backend_locked_shots() { # MODE ID BODY DATA
  local locked_id="$2" locked_body="$3" locked_data="$4" locked_name="${2#vgs.}"
  local locked=false link="$devices_system_root/usr/bin/tailscale"
  tree_has "shell/plugins/$locked_id/Panel.qml" switchUnlock && locked=true
  devices_ready backend-locked-shot || return 0
  device_reply nmcli 0 "" -t -f NAME,TYPE,STATE connection show
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/mullvad.json")" status --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/accounts.json")" switch --list --json
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/suggest-none.txt")" exit-node suggest
  device_reply tailscale 0 "" get operator
  device_reply systemctl 0 "" is-active --quiet tailscaled.service
  shots_baseline_safety expect "the core's system steps resolve in the fakes' tree for the locked VPN shot" prefixed devices_system_tree
  ln -sfn -- "$shim/tailscale" "$link"
  expect "VPN enables for its locked shot" ok ipc shell setPluginEnabled "$locked_id" true
  expect_poll "VPN's widget is built for its locked shot" True record_exists "$locked_id"
  tree_rescan "a scan probes Tailscale's access step for the locked VPN shot"
  expect_poll "an unset operator offers Allow for the locked VPN shot" allow vpn_locked_setup
  click_centre "$(bar_key)" "$locked_id" || fail "the click on the VPN widget failed for its locked shot"
  expect_poll "the VPN widget opens its locked dropdown" shown vpn_locked_panel
  expect_poll "the locked dropdown reads the running tailnet" '"running"' vpn_locked_state
  take "${locked_name}-locked-$1-flyout"

  if vpn_locked_hover "the pointer rests on the locked header switch" Switch ""; then
    vpn_locked_wait "$locked" "the pointer opens the switch's reason" open vpn_locked_tip
    take_posed "${locked_name}-locked-$1-switch-hover"
  fi

  park_pointer
  if vpn_locked_tab_to '["Switch",""]'; then
    vpn_locked_wait "$locked" "Tab reaches the locked header switch" '["Switch",""]' ipc smoke activeFocusItem panel "$locked_id"
    vpn_locked_wait "$locked" "keyboard focus opens the switch's reason" open vpn_locked_tip
    take_posed "${locked_name}-locked-$1-switch-focus"
    if type_keys -k Tab; then
      vpn_locked_wait "$locked" "Tab reaches the switch's unlock mark" '["IconButton","Let my login control Tailscale"]' ipc smoke activeFocusItem panel "$locked_id"
      take_posed "${locked_name}-locked-$1-mark-focus"
    else
      fail "Tab from the locked header switch failed"
    fi
  fi

  expect "the locked dropdown hides before sign-in" ok ipc shell hide panel "$locked_id"
  device_reply tailscale 0 "$(<"$repo/scripts/fixtures/tailscale/logged-out.json")" status --json
  expect "VPN refreshes over the signed-out stand-in" ok ipc "$locked_id" invoke refresh ""
  expect_poll "VPN publishes the signed-out tailnet" '"signed-out"' vpn_locked_published
  click_centre "$(bar_key)" "$locked_id" || fail "the click on the VPN widget failed for its locked sign-in shot"
  expect_poll "the VPN widget opens its signed-out dropdown" shown vpn_locked_panel
  expect_poll "the locked dropdown reads the signed-out tailnet" '"signed-out"' vpn_locked_state
  if vpn_locked_hover "the pointer rests on the locked Sign in" Button "${locked_name}-sign-in"; then
    vpn_locked_wait "$locked" "the pointer opens Sign in's reason" open vpn_locked_tip
    take_posed "${locked_name}-locked-$1-sign-in-hover"
  fi

  park_pointer
  expect "the signed-out dropdown hides" ok ipc shell hide panel "$locked_id"
  expect "VPN disables after its locked shot" ok ipc shell setPluginEnabled "$locked_id" false
  rm -f -- "$link"
  device_reply_clear tailscale
  device_reply_clear nmcli
  device_reply_clear systemctl
  tree_rescan "a scan finds no Tailscale after the locked VPN shot"
}
vpn_locked_setup() { ipc smoke statusValues "$locked_id" | py_reply 'import json,sys; v=json.load(sys.stdin).get("setup"); print("unpublished" if v is None else v.get("action", "none"))'; }
vpn_locked_published() { ipc smoke statusValues "$locked_id" | py_reply 'import json,sys; v=json.load(sys.stdin).get(sys.argv[1]); print("unpublished" if v is None else json.dumps(v["state"]))' "$locked_data"; }
vpn_locked_state() { ipc smoke readDescendant panel "$locked_id" "$locked_body" "$locked_data" | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["state"]))'; }
vpn_locked_tip() {
  local chrome
  chrome="$(shot_chrome_read)" || return
  [[ $chrome == *tooltip* ]] && echo open || echo closed
}
# vpn_locked_point TYPE NAME: `X Y`, where the pointer rests on the first
# shown TYPE under the VPN flyout whose objectName is NAME, enabled or not:
# itemGeometry finds enabled controls alone, and an older tree disables
# these. A Switch is pointed on its track, the Rectangle child that
# leaves out the unlock mark the switch is wider by; another item on its
# centre. descendantGeometry's boxes are mapToGlobal's, the frame
# itemGeometry hands point_item for a panel item, so they are layout
# positions; `absent` without such an item.
vpn_locked_point() { # TYPE NAME
  ipc smoke descendantGeometry panel "$locked_id" | py_reply '
import json, sys
items, (kind, name) = json.load(sys.stdin), sys.argv[1:]
at = next((i for i, item in enumerate(items) if item["type"] == kind and item.get("name", "") == name and item["visible"]), None)
box = None if at is None else items[at]["box"]
if box is not None and kind == "Switch":
    box = next((item["box"] for item in items if item["parent"] == at and item["type"].endswith("Rectangle")), None)
print("absent" if box is None else "%d %d" % (box[0] + box[2] / 2, box[1] + box[3] / 2))' "$1" "$2"
}
# vpn_locked_hover LABEL TYPE NAME: the pointer on vpn_locked_point's
# point by two motions, without reading a hover state, which a plainly
# disabled control never reports.
vpn_locked_hover() { # LABEL TYPE NAME
  local at x y
  at="$(vpn_locked_point "$2" "$3")" || at=unreadable
  [[ $at =~ ^[0-9]+\ [0-9]+$ ]] || { fail "$1: no shown $2 \"$3\" in the VPN flyout: $at"; return 1; }
  read -r x y <<<"$at"
  if hover "$((x - 6))" "$y" && hover "$x" "$y"; then ok "$1"; else fail "$1: the hover failed"; return 1; fi
}
# vpn_locked_tab_to WANT: Tab, up to 8 presses, until the flyout's focused
# item reads WANT; each press waits up to 1 s for the reading to move, so
# a reading taken before the key landed never adds a press. An older
# tree's disabled switch takes no focus, so this ends at the bound there.
vpn_locked_tab_to() { # WANT
  local at before
  at="$(ipc smoke activeFocusItem panel "$locked_id")" || at=unreadable
  # The locked Tailscale flyout opens on its body and reaches the header
  # switch only after wrapping past its rows and footer: 10 stops.
  for _ in $(seq 1 20); do
    [[ $at == "$1" ]] && return 0
    before="$at"
    type_keys -k Tab || { fail "Tab in the locked VPN dropdown failed"; return 1; }
    for _ in $(seq 1 10); do
      at="$(ipc smoke activeFocusItem panel "$locked_id")" || at=unreadable
      [[ $at != "$before" ]] && break
      sleep 0.1
    done
  done
}
# vpn_locked_wait LOCKED LABEL WANT CMD...: expect_poll on a tree that draws
# the lock; on an older tree, which may never reach WANT, 25 reads 0.2 s
# apart that end at WANT or log the last reading.
vpn_locked_wait() { # LOCKED LABEL WANT CMD...
  local locked="$1" label="$2" want="$3" got=unread
  shift 3
  if "$locked"; then expect_poll "$label" "$want" "$@"; return; fi
  for _ in $(seq 1 25); do
    got="$("$@")" || got=unreadable
    [[ $got == "$want" ]] && return 0
    sleep 0.2
  done
  printf 'sandbox-shots: vpn-locked tree=%s step=%s want=%s read=%s\n' "${rev:-checkout}" "$label" "$want" "$got"
}
vpn_locked_panel() {
  local geometry
  geometry="$(ipc smoke instanceGeometry panel "$locked_id")" || return $?
  [[ $geometry != absent ]] && echo shown || echo hidden
}
network_shot_shown() {
  local box
  box="$(ipc smoke instanceGeometry window vgs.network)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
network_shot_other_reveal() { ipc smoke revealText window vgs.system Button 'Other Network…' | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
network_shot_cancel_reveal() { ipc smoke revealText window vgs.system Button Cancel | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
network_shot_wifi_take() { # MODE open|closed
  local name="network-$1-wifi-device-$2" surface='window:System Settings'
  local reveal view crop label
  local -a boxes=()
  # System Settings has separate navigation and content viewports. Reveal
  # the section heading in its own view, then read that view for the crop.
  if ! reveal="$(ipc smoke revealText window vgs.system SectionHeader 'Wi-Fi options')" || [[ ! $reveal =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    fail "shot $name: Wi-Fi options did not scroll into view: ${reveal:-no reply}"
    return 1
  fi
  view="$(ipc smoke viewHolding window vgs.system 'Wi-Fi options')" || { fail "shot $name: the Wi-Fi viewport was unreadable"; return 1; }
  boxes+=("$(ipc smoke shownWindowGeometry window vgs.network SectionHeader 'Wi-Fi options')") || return 1
  boxes+=("$(ipc smoke shownWindowGeometry window vgs.network "$disclosure_row" 'Wi-Fi device')") || return 1
  for label in 'Forget' 'Share QR code'; do
    boxes+=("$(ipc smoke shownWindowGeometry window vgs.network RowAction "$label")") || return 1
  done
  if [[ $2 == open ]]; then
    boxes+=("$(ipc smoke shownWindowGeometry window vgs.network Field 'IP4.ADDRESS[1]')") || return 1
  fi
  if [[ $view != \{* ]] || ! crop="$(shot_scroll_crop "$surface" "$view" "${boxes[@]}")"; then
    fail "shot $name: Wi-Fi options did not fit its viewport"
    return 1
  fi
  record_item "$name" "$crop"
  # At a tall viewport the closed pose can match the Network pane shot.
  # Take a fresh settled frame after verifying the target and its crop.
  if [[ $2 == closed ]]; then shot_last_hash="" take "$name"; else take "$name"; fi
}
network_shot_reveal() { ipc smoke revealText window vgs.system "$disclosure_row" enp10s0 | py_reply 'import json,sys; json.load(sys.stdin); print("scrolled")'; }
network_shot_panel() {
  local box
  box="$(ipc smoke instanceGeometry panel vgs.network)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
network_shot_details() { ipc smoke networkDetails window | py_reply 'import json,sys; s=sys.stdin.read(); print(s.startswith("{") and len(json.loads(s)["rows"]) > 0)'; }
network_shot_names() { ipc smoke readDescendant window vgs.network NetworkBody rows | py_reply 'import json,sys; print(json.dumps([[r["name"],r["security"],r["known"]] for r in json.load(sys.stdin)]))'; }
network_shot_dns_managed() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["network"]["dns"].get("configurationManaged")))'; }
network_shot_dns_problem() { ipc smoke readMatchingDescendant window vgs.network Callout objectName network-problem text | py_reply 'import json,sys; print(json.load(sys.stdin))'; }
network_shot_known() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(any(r["known"] for r in json.load(sys.stdin)["network"]["wifi"]))'; }
network_shot_action() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(json.load(sys.stdin)["network"]["action"]["kind"])'; }
network_shot_prompt() { ipc smoke statusValues vgs.network | py_reply 'import json,sys; print(bool(json.load(sys.stdin)["network"]["prompt"]))'; }

# Source drift is terminal for a shell. Capture one theme per world and
# never accept Restart; the world's existing owner ends the captured shell.
# restart_shot_armed: `armed` once the core's source watcher is ready and
# has seen no change, else its state.
restart_shot_armed() {
  ipc smoke coreWatchState | py_reply 'import json,sys; s=json.load(sys.stdin); print("armed" if s["ready"] and not s["changed"] and s["error"] == "" else json.dumps(s))'
}
restart_shot_owed() {
  ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin)["notices"]["restart"]))'
}
scene_restart-owed() { # MODE
  local saved="$sandbox/restart-shot-qmldir" qmldir="$repo/shell/Ui/qmldir"
  if [[ ${#mode_list[@]} -ne 1 || ${#scenes[@]} -ne 1 ]]; then
    fail "restart-owed needs one theme and one scene per capture world"
    return 1
  fi
  close_notices
  shots_baseline_safety expect_poll "the restart capture's source watcher is armed" armed restart_shot_armed
  expect "the restart capture starts without restart debt" false restart_shot_owed
  cp -- "$qmldir" "$saved"
  printf '\n' >>"$qmldir"
  expect_poll "the production source watcher owes the restart notice" true restart_shot_owed
  expect_poll "the restart notice maps its real surface" 1 layer_count vgs:notice
  expect_poll "the restart notice holds the keyboard before capture" true ipc smoke noticeFocused
  ipc smoke noticeDrawn >"$SHOT_DIR/restart-owed-$1-state.json"
  park_pointer
  take "restart-owed-$1"
  type_keys -k Escape || fail "sending Escape to the restart notice failed"
  expect_poll "Escape dismisses the captured restart notice" 0 layer_count vgs:notice
  cp -- "$saved" "$qmldir"
  cmp -- "$saved" "$qmldir" || fail "the restart capture's source bytes were not restored"
}

# A window's render thread opens the font files again at its first frame
# (the VGS-2359 cause note in scripts/smoke/rows/core-drift.sh), so a
# shell that loads the bundled files draws a window first shown after the
# rewrite with the start's glyph numbers in the new font's shapes. The
# panel is built before the rewrite, since restart debt holds first
# builds; each summon after a hide draws a new window. The panel draws
# its label on the shared Surface, as a shipped panel does, so each theme's
# text shows on its own fill.
scene_font-rewrite() { # MODE
  local fonts="$repo/shell/assets/fonts" saved="$sandbox/font-rewrite-InterVariable.ttf"
  local panel="$home/.config/vgshell/plugins/acme.font-rewrite"
  if [[ ${#mode_list[@]} -ne 1 || ${#scenes[@]} -ne 1 ]]; then
    fail "font-rewrite needs one theme and one scene per capture world"
    return 1
  fi
  close_notices
  mkdir -p -- "$panel"
  printf '{ "schemaVersion": 1, "id": "acme.font-rewrite", "name": "Font rewrite", "version": "0.1.0", "author": "acme", "description": "capture fixture whose panel draws display text",\n  "kinds": ["panel"], "entryPoints": { "panel": "Panel.qml" }, "capabilities": [] }\n' >"$panel/manifest.json"
  printf 'import QtQuick\nimport qs.Ui\nItem {\n    property var shell: null\n    implicitWidth: 720\n    implicitHeight: 160\n    function open(payloadJson) {}\n    function close() {}\n    Surface { anchors.fill: parent }\n    Label {\n        anchors.centerIn: parent\n        role: "display"\n        text: "Readable after the update"\n    }\n}\n' >"$panel/Panel.qml"
  tree_rescan "the font-rewrite panel fixture is scanned"
  expect_poll "the font-rewrite panel fixture is listed" True plugin_known acme.font-rewrite
  expect "enabling the font-rewrite panel fixture is allowed" ok ipc shell setPluginEnabled acme.font-rewrite true
  expect "the font-rewrite panel builds before the rewrite" ok ipc shell summon panel acme.font-rewrite '{}'
  expect_poll "the font-rewrite panel maps before the rewrite" 1 layer_count vgs:panel
  expect "the font-rewrite panel hides before the rewrite" ok ipc shell hide panel acme.font-rewrite
  expect_poll "the font-rewrite panel leaves no surface before the rewrite" 0 layer_count vgs:panel
  shots_baseline_safety expect_poll "the font-rewrite capture's source watcher is armed" armed restart_shot_armed
  expect "the font-rewrite capture starts without restart debt" false restart_shot_owed
  cp -p -- "$fonts/InterVariable.ttf" "$saved"
  rm -- "${fonts:?}/InterVariable.ttf"
  cat -- "$fonts/JetBrainsMono-Variable.ttf" >"$fonts/InterVariable.ttf"
  expect_poll "the source watcher owes the restart notice for the rewritten font" true restart_shot_owed
  expect_poll "the restart notice after the rewrite maps its real surface" 1 layer_count vgs:notice
  expect_poll "the restart notice after the rewrite holds the keyboard before capture" true ipc smoke noticeFocused
  ipc smoke noticeDrawn >"$SHOT_DIR/font-rewrite-$1-notice-state.json"
  take "font-rewrite-$1-notice"
  type_keys -k Escape || fail "sending Escape to the restart notice after the rewrite failed"
  expect_poll "Escape dismisses the restart notice after the rewrite" 0 layer_count vgs:notice
  expect "the font-rewrite panel summons a new window after the rewrite" ok ipc shell summon panel acme.font-rewrite '{}'
  expect_poll "the font-rewrite panel maps after the rewrite" 1 layer_count vgs:panel
  take "font-rewrite-$1-panel"
  expect "the font-rewrite panel hides after the rewrite" ok ipc shell hide panel acme.font-rewrite
  cp -p -- "$saved" "$fonts/InterVariable.ttf"
  cmp -- "$saved" "$fonts/InterVariable.ttf" || fail "the font-rewrite capture's font bytes were not restored"
  expect "disabling the font-rewrite panel fixture is allowed" ok ipc shell setPluginEnabled acme.font-rewrite false
  rm -rf -- "${panel:?}"
}

scene_dialog() { # MODE
  expect "enabling acme.needs is allowed" ok ipc shell setPluginEnabled acme.needs true
  expect_poll "the notice shows for acme.needs" '"acme.needs"' notice_plugin
  expect_poll "the notice maps its surface" 1 layer_count vgs:notice
  park_pointer
  take "dialog-$1"
  type_keys -k Escape || fail "sending Escape to the notice failed"
  expect_poll "Escape closes the notice" 0 layer_count vgs:notice
  expect "disabling acme.needs is allowed" ok ipc shell setPluginEnabled acme.needs false
}

scene_by-hand() { # MODE
  expect "enabling acme.needs for the by-hand notice is allowed" ok ipc shell setPluginEnabled acme.needs true
  expect_poll "the by-hand notice shows for acme.needs" '"acme.needs"' notice_plugin
  expect_poll "the by-hand notice maps its surface" 1 layer_count vgs:notice
  expect "the by-hand notice offers Close alone" '["Close"]' notice_drawn_key actions
  expect "the by-hand notice says to install by hand" true notice_message_hold "by hand"
  park_pointer
  take "by-hand-$1"
  type_keys -k Escape || fail "sending Escape to the by-hand notice failed"
  expect_poll "Escape closes the by-hand notice" 0 layer_count vgs:notice
  expect "disabling acme.needs after the by-hand shot is allowed" ok ipc shell setPluginEnabled acme.needs false
}

scene_reset() { # MODE
  local marker backup
  expect "reset with no terminal asks the running shell" shell=asked shot_reset_ask
  expect_poll "the reset question maps" 1 layer_count vgs:notice
  expect_poll "the reset question title is shown" '"Reset VGS?"' notice_drawn_key title
  park_pointer
  take "reset-ask-$1"
  type_keys -k Escape || fail "sending Escape to the reset question failed"
  expect_poll "Escape closes the reset question" 0 layer_count vgs:notice

  marker="$home/.local/state/vgshell/reset-backup"
  backup="$home/.local/state/vgshell/reset-shot-backup"
  mkdir -p -- "$backup"
  printf '%s\n' "$backup" >"$marker"
  stop_shell
  start_shell "$tree" "$sandbox/shell-reset-$1.log"
  expect_poll "the reset-done notice maps" 1 layer_count vgs:notice
  expect_poll "the reset-done title is shown" '"VGS was reset"' notice_drawn_key title
  park_pointer
  take "reset-done-$1"
  type_keys -k Escape || fail "sending Escape to the reset-done notice failed"
  expect_poll "Escape hides the reset-done notice" 0 layer_count vgs:notice
  rm -f -- "$marker"
  rm -rf -- "$backup"
}

# Every surface class again on a monitor 480 by 720 logical pixels.
scene_narrow() { # MODE
  narrow_begin
  gallery_pages=2
  scene_bar "$1-narrow"
  scene_panels "$1-narrow"
  scene_devtools "$1-narrow"
  scene_dialog "$1-narrow"
  ! scene_ships lock || scene_lock "$1-narrow"
  scene_launcher "$1-narrow"
  scene_notifications "$1-narrow"
  scene_gallery "$1-narrow"
  gallery_pages=12
  narrow_end
}

lock_core() { ipc shell lent | py_reply 'import json,sys; l=json.load(sys.stdin)["lock"]; print(json.dumps([l["requested"], l["secure"], l["content"]]))'; }
lock_failures() { ipc vgs.lock invoke status '' | py_reply 'import json,sys; print(json.load(sys.stdin)["failures"])'; }
# lock_fail N: N wrong attempts through the service's own failure step,
# with no PAM.
lock_fail() {
  local i
  for ((i = 0; i < $1; i++)); do
    [[ $(ipc smoke invokeInstance service vgs.lock fail '') != no-function ]] || { fail "vgs.lock has no fail()"; return; }
  done
}
scene_lock() { # MODE
  local probe
  probe="$(plugin_enabled acme.probe)" || probe=unreadable
  [[ $probe != True ]] || expect "disabling the probe fixture, which holds lock, is allowed" ok ipc shell setPluginEnabled acme.probe false
  expect "enabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock true
  expect_poll "vgs.lock is built" True record_exists vgs.lock
  expect "the lock answers ok" ok ipc vgs.lock invoke lock ''
  expect_poll "the lock is confirmed with the lock screen" '[true, true, true]' lock_core
  take "lock-$1"
  lock_fail 1
  expect_poll "one wrong attempt is shown" 1 lock_failures
  take "lock-$1-wrong"
  lock_fail 9
  expect_poll "ten wrong attempts are shown" 10 lock_failures
  take "lock-$1-pause"
  expect "the probe releases the lock" ok ipc smoke sessionUnlock
  expect_poll "the core holds no lock" '[false, false, true]' lock_core
  expect "disabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock false
  expect_poll "vgs.lock is gone" False record_exists vgs.lock
  [[ $probe != True ]] || expect "re-enabling the probe fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
}

# A plugin's message to the user, as the tree draws it: a core toast where
# the tree ships shell/Core/Toasts.qml, else the system notification
# vgs.notifications draws. The clipboard's paste failure is a message that
# answers one key press, its unsaved history a lasting one, and the lock's
# warning that the computer slept unlocked shows once the lock ends. Both
# trees' vgs.clipboard has notice(title, message), which a tree with toasts
# calls with two arguments and drops the third, and both trees' vgs.lock
# has released(reason).
messages_toasts=false
[[ -f $tree/shell/Core/Toasts.qml ]] && messages_toasts=true
messages_shown() {
  if "$messages_toasts"; then
    ipc shell lent | py_reply 'import json,sys; print(len(json.load(sys.stdin)["toasts"]["visible"]))'
  else
    notes status | py_reply 'import json,sys; print(json.load(sys.stdin)["onScreen"])'
  fi
}
messages_silence() { notes status | py_reply 'import json,sys; print(str(json.load(sys.stdin)["silence"]).lower())'; }
# messages_clear PLUGIN: a toast ends with its plugin's instance; a
# notification is dismissed, `none` when no card shows, and its History
# cleared.
messages_clear() { # PLUGIN
  local reply
  if "$messages_toasts"; then
    expect "disabling $1 ends its toasts" ok ipc shell setPluginEnabled "$1" false
    expect_poll "$1 is gone" False record_exists "$1"
    expect "enabling $1 again is allowed" ok ipc shell setPluginEnabled "$1" true
    expect_poll "$1 is built again" True record_exists "$1"
  else
    reply="$(notes dismiss-all)" || reply=unread
    [[ $reply == ok || $reply == none ]] || fail "dismissing the notifications answered $reply"
    expect "the history clears" ok notes clear-history
  fi
  expect_poll "no message is left on screen" 0 messages_shown
}
page_links_text='[Probe page](page:acme.probe) holds the probe.'
page_links_forward=false
tree_has shell/Ui/controls/FormRow.qml 'signal warningPageActivated' && page_links_forward=true
scene_page-links() { # MODE
  local box layer x y
  expect "the page link panel opens" ok ipc shell summon panel acme.surfaces '{}'
  expect_poll "the page link panel is mapped" 1 layer_count vgs:panel
  summon_drawn panel acme.surfaces || { fail "the page link panel never drew"; return; }
  park_pointer
  take "page-links-$1-panel"
  if "$page_links_forward"; then
    box="$(ipc smoke windowGeometry panel acme.surfaces LinkText "$page_links_text")" || box=unread
    [[ $box == \[* ]] || { fail "the page link line is unreadable: $box"; return; }
    layer="$(surface_box vgs:panel)" || { fail "the page link panel's box is unreadable"; return; }
    read -r x y < <(python3 -c 'import json,sys; b=json.loads(sys.argv[1]); l=json.loads(sys.argv[2]); print(int(l[0] + b[0] + 8), int(l[1] + b[1] + b[3] / 2))' "$box" "$layer")
    hover "$x" "$y" || fail "the pointer did not reach the page link"
    expect_poll "the pointer on the page link reaches its words" true ipc smoke readMatchingDescendant panel acme.surfaces LinkText text "$page_links_text" hoveredLink
    click "$x" "$y" || fail "the click on the page link failed"
    expect_poll "the page link opens the probe fixture's page" '"acme.probe"' settings_page
    park_pointer
    take "page-links-$1-opened"
    settings_close
  fi
  ipc shell hide panel acme.surfaces >/dev/null || true
  expect_poll "the page link panel is gone" 0 layer_count vgs:panel
}
# A bar item's tooltip that names another plugin's page. A tree that ships
# the acme.tiplink fixture draws the reference as a link: the pointer
# crosses from the item onto the link's words, and then, with the bar's
# window holding the keyboard as the fixture has it take it, Tab puts the
# focus ring on those words. An older tree gets a widget with the same
# item and tooltip, and its one shot is that tooltip under the pointer on
# the item, since the pointer cannot leave the item there.
tooltip_link_call() { ipc smoke invokeInstance "$(bar_key)" acme.tiplink "$1" "${2:-}"; }
scene_tooltip-link() { # MODE
  local at x y step
  hover_widget "the pointer rests on the tooltip link item" acme.tiplink || return
  expect_poll "the tooltip link item's tooltip opens" true tooltip_opened acme.tiplink
  if [[ ! -f $fixtures/acme.tiplink/Widget.qml ]]; then
    take_posed "tooltip-link-$1-pointer"
    park_pointer
    expect_poll "the tooltip link item's tooltip closes" false tooltip_opened acme.tiplink
    return
  fi
  at="$(centre_of "$(tooltip_link_call linkGeometry)")" || at=none
  if [[ $at == none ]]; then fail "the tooltip's link has no box"; return; fi
  read -r x y <<<"$at"
  hover "$x" "$y" || fail "the pointer did not reach the tooltip's link"
  expect_poll "the pointer is on the tooltip" true ipc smoke readInstance "$(bar_key)" acme.tiplink tooltipHovered
  take_posed "tooltip-link-$1-pointer"
  park_pointer
  expect_poll "the tooltip closes after the pointer leaves it" false tooltip_opened acme.tiplink
  shots_baseline_safety expect "the bar window takes the keyboard for the ring" ok tooltip_link_call holdKeyboard true
  for step in 2 3; do
    at="$(ipc smoke instanceGeometry "$(bar_key)" vgs.bar | py_reply 'import json,sys; x,y,w,h=json.load(sys.stdin); print(int(x+int(sys.argv[1])), int(y+h/2))' "$step")" || at=none
    read -r x y <<<"$at"
    [[ $x =~ ^[0-9]+$ ]] && hover "$x" "$y" || fail "moving the pointer onto the bar failed"
  done
  shots_baseline_safety expect_poll "the tooltip link item holds the focus a Tab gives" true tooltip_link_call focusItem
  expect_poll "keyboard focus opens the item's tooltip" true tooltip_opened acme.tiplink
  type_keys -k Tab || fail "sending Tab to the bar failed"
  expect_poll "Tab makes the tooltip's link current" 1 ipc smoke readInstance "$(bar_key)" acme.tiplink currentLine
  take_posed "tooltip-link-$1-ring"
  type_keys -k Escape || fail "sending Escape to the bar failed"
  expect_poll "Escape closes the tooltip" false tooltip_opened acme.tiplink
  shots_baseline_safety expect "the bar window gives the keyboard back" ok tooltip_link_call holdKeyboard false
  park_pointer
}
scene_plugin-messages() { # MODE
  local probe silence_found=false
  if ! "$messages_toasts"; then
    # The status function registers once the store is read, after the
    # plugin is built: 10 s at most, polled as expect_poll polls.
    for _ in $(seq 1 50); do
      silence_found="$(messages_silence)" || silence_found=unread
      [[ $silence_found == unread || $silence_found == empty ]] || break
      sleep 0.2
    done
    [[ $silence_found == true || $silence_found == false ]] || fail "Silence is unreadable before the plugin messages: $silence_found"
    [[ $silence_found == false ]] || expect "Silence goes off for the plugin messages" off notes silence off
  fi
  expect_poll "the clipboard history's store is ready" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect_poll "no message shows at first" 0 messages_shown
  local paste_failure='The entry is on the clipboard. Paste it with the key of the application.'
  if tree_has shell/plugins/vgs.clipboard/Service.qml '"Copied to the clipboard. Paste it in the app."'; then
    paste_failure='Copied to the clipboard. Paste it in the app.'
  fi
  expect "the clipboard's paste failure is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    "{\"args\": [\"Paste failed\", \"$paste_failure\", true]}"
  expect_poll "the paste failure shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-transient"
  messages_clear vgs.clipboard
  expect_poll "the clipboard history's store is ready again" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect "the clipboard's unsaved history is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    '{"args": ["Clipboard history is not saved", "The history file cannot be written.", false]}'
  expect_poll "the unsaved history shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-lasting"
  messages_clear vgs.clipboard
  expect_poll "the clipboard history's store is ready for the page reference" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect "the clipboard's message with a page reference is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    '{"args": ["Clipboard history is off", "Turn it on in [Settings > Clipboard](page:vgs.clipboard).", false]}'
  expect_poll "the page reference message shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-page-reference"
  # A click on the card opens Settings on the page its link names, and the
  # card leaves.
  if ! "$messages_toasts"; then
    if point_item vgs:layer vgs.notifications NotificationCard summary "Clipboard history is off" >/dev/null; then
      ok "the pointer rests on the page reference card"
      take_posed "plugin-messages-$1-page-reference-hover"
    else
      fail "the page reference card never reported the pointer"
    fi
    click_item vgs:layer vgs.notifications NotificationCard summary "Clipboard history is off" 24 - || fail "the click on the page reference card failed"
    expect_poll "the page reference card opens Settings on the Clipboard page" '"vgs.clipboard"' settings_page
    expect_poll "the page reference card leaves" 0 messages_shown
    park_pointer
    take "plugin-messages-$1-page-reference-opened"
    settings_close
  fi
  messages_clear vgs.clipboard
  expect_poll "the clipboard history's store is ready for the file reference" '"ready"' ipc smoke readInstance service vgs.clipboard store
  expect "the clipboard's message with a file reference is sent" "" ipc smoke invokeInstanceArgs service vgs.clipboard notice \
    '{"args": ["Clipboard history is off", "Its setting is saved in [the shell settings file](file:vgshell%2Fshell.json).", false]}'
  expect_poll "the file reference message shows" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-file-reference"
  messages_clear vgs.clipboard
  probe="$(plugin_enabled acme.probe)" || probe=unreadable
  [[ $probe != True ]] || expect "disabling the probe fixture, which holds lock, is allowed" ok ipc shell setPluginEnabled acme.probe false
  expect "enabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock true
  expect_poll "vgs.lock is built" True record_exists vgs.lock
  expect "the lock answers ok" ok ipc vgs.lock invoke lock ''
  expect_poll "the lock is confirmed with the lock screen" '[true, true, true]' lock_core
  expect "a sleep the lock did not confirm is released" "" ipc smoke invokeInstanceArgs service vgs.lock released '{"args": ["timeout"]}'
  expect "no message shows over the lock screen" 0 messages_shown
  expect "the probe releases the lock" ok ipc smoke sessionUnlock
  expect_poll "the core holds no lock" '[false, false, true]' lock_core
  expect_poll "the warning shows once the lock ends" 1 messages_shown
  park_pointer
  take "plugin-messages-$1-lock"
  messages_clear vgs.lock
  expect "disabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock false
  expect_poll "vgs.lock is gone" False record_exists vgs.lock
  [[ $probe != True ]] || expect "re-enabling the probe fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
  [[ $silence_found != true ]] || expect "Silence goes back on after the plugin messages" on notes silence on
}

# The vgs.polkit prompt, asking and after a failed attempt, over the
# probe's stand-in flow (polkitStandInOpen in scripts/smoke/Probe.qml): the
# plugin's own Prompt.qml in a stand-in of the summon host's overlay
# surface. vgs.polkit stays disabled and nothing is typed; the scene reads
# that no request went live, that the stand-in was never submitted and
# that no authentication helper ran while it was open
# (docs/decisions/D062-native-lock-and-polkit-plugins.md).
polkit_flows() { ipc shell lent | py_reply 'import json,sys; print(json.load(sys.stdin)["polkitFlows"])'; }
scene_polkit() { # MODE
  local shots_baseline_assertions=false
  local watch_log="$sandbox/shots-polkit-$1-auth.log"
  auth_watch_start "$watch_log"
  expect "vgs.polkit stays disabled for its prompt's shots" False plugin_enabled vgs.polkit
  expect "the stand-in prompt opens" ok ipc smoke polkitStandInOpen "$repo/shell/plugins/vgs.polkit/Prompt.qml"
  expect_poll "the stand-in prompt maps its surface" 1 layer_count vgs:overlay
  park_pointer
  take "polkit-$1"
  expect "the stand-in flow reads a failed attempt" ok ipc smoke polkitStandInFail
  take "polkit-$1-failed"
  expect "the prompt closes and cancels only the stand-in, which was never submitted" '{"submits":0,"cancels":1}' ipc smoke polkitStandInDrop
  expect_poll "the stand-in prompt's surface is gone" 0 layer_count vgs:overlay
  expect "no authentication request went live in this shell" 0 polkit_flows
  expect "no authentication helper runs under the shell" none auth_helpers "$shell_qs_pid"
  kill "$auth_watch_pid" 2>/dev/null || fail "stopping the helper watcher pid $auth_watch_pid failed"
  expect "while the prompt was open, the watcher saw no authentication helper" "" cat -- "$watch_log"
}

# The login screen: the core's greeter host over vgs.greeter's view
# (docs/decisions/D101-greeter-host-and-greeter-system-step.md), with the smoke's fixture sessions, the
# mode's theme file and one fixture account.
scene_displays-primary() { # MODE
  # This scene keeps both outputs in nonnegative layout coordinates,
  # which the capture harness's pointer-parking contract requires.
  local primary=VGS-PRIMARY first_output tree_state
  devices_ready displays-primary-shot || return 1
  tree_state="$(devices_system_tree)" || { fail "the primary shot's fake system tree is unavailable"; return 1; }
  expect "the primary shot enables Displays" ok ipc shell setPluginEnabled vgs.displays true
  expect "the primary shot enables System Settings" ok ipc shell setPluginEnabled vgs.system true
  expect_poll "the primary shot lists its brightness fixtures" 3 displays_listed
  expect "the primary shot adds its second output" ok create_output "$primary"
  first_output="$(ipc smoke readInstance service vgs.displays outputs | py_reply 'import json,sys; print(json.load(sys.stdin)[0]["identifier"])')" || return 1
  expect "the primary shot assigns the XDR" ok ipc vgs.displays invoke assign "{\"device\":\"usb:class/hidraw/hidraw0/device#VGSSMOKEXDR01\",\"output\":\"$first_output\"}"
  expect "the primary shot opens Displays" ok ipc shell summon window vgs.system '{"pane":"vgs.displays"}'
  expect_poll "the primary shot mounts Displays" '["vgs.displays"]' window_panes
  if grep -q -F -- '"primaryOutput"' "$repo/shell/plugins/vgs.displays/manifest.json"; then
    expect "the Displays pane saves its primary selection" ok ipc smoke invokeInstance window vgs.displays setPrimaryOutput "$primary"
  fi
  park_pointer
  take "displays-primary-$1"
  expect "the primary shot closes System Settings" ok ipc shell hide window vgs.system
  expect_poll "the primary shot closes its window" hidden system_shown
  expect "the primary shot removes its second output" ok hypr output remove "$primary"
}

scene_greeter() { # MODE
  local dir="$sandbox/shots-greeter-$1" word base_path="" pid ready=false
  local primary=VGS-PRIMARY saved_output="$SHOT_OUTPUT"
  mkdir -p -- "$dir/config/vgshell" "$dir/state" "$dir/bin"
  if [[ -f $home/.config/vgshell/theme.json ]]; then cp -- "$home/.config/vgshell/theme.json" "$dir/config/vgshell/theme.json"; fi
  printf '#!/bin/sh\n[ "$1" = passwd ] || exit 2\necho "alex:x:1000:1000:Alex Doe:/home/alex:/bin/bash"\n' >"$dir/bin/getent"
  chmod 755 "$dir/bin/getent"
  expect "the greeter shot adds its saved non-first primary" ok create_output "$primary"
  printf '{"outputs":{},"primaryOutput":"%s"}\n' "$primary" >"$dir/config/vgshell/displays.json"
  for word in "${shell_env[@]}"; do [[ $word != PATH=* ]] || base_path="${word#PATH=}"; done
  spawn_display "$dir/greeter.log" "${shell_env[@]}" "${bundled_fonts[@]}" PATH="$dir/bin:$base_path" \
    XDG_DATA_DIRS="$checkout/scripts/smoke/fixtures/greeter/share-a:$checkout/scripts/smoke/fixtures/greeter/share-b" \
    XDG_CONFIG_HOME="$dir/config" XDG_STATE_HOME="$dir/state" \
    VGS_GREETER_VIEW="$repo/shell/plugins/vgs.greeter/Greeter.qml" -- qs -p "$repo/shell/greeter.qml"
  pid="$spawn_pid"
  for _ in $(seq 1 100); do
    if grep -q -F -- "greeter: sessions=" "$dir/greeter.log"; then ready=true; break; fi
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.2
  done
  if [[ $ready == true ]]; then ok "the greeter host lists its sessions"; else fail "the greeter host listed no sessions: $(tail -n 5 -- "$dir/greeter.log")"; fi
  expect_poll "the greeter host maps both screens" 2 layer_count vgs:greeter
  park_pointer
  take "greeter-$1"
  SHOT_OUTPUT="$primary"
  take "greeter-primary-$1"
  SHOT_OUTPUT="$saved_output"
  kill -TERM "$pid" 2>/dev/null || fail "stopping the greeter host pid $pid failed"
  wait "$pid" 2>/dev/null || true
  expect_poll "the greeter host's surface is gone" 0 layer_count vgs:greeter
  expect "the greeter shot removes its primary fixture" ok hypr output remove "$primary"
}

scene_screensaver() { # MODE
  if ! command -v ttfx >/dev/null 2>&1; then
    printf 'sandbox-shots: scene=screensaver mode=%s status=not-measured missing=ttfx\n' "$1"
    unmeasured=$((unmeasured + 1))
    return 0
  fi
  python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
path = sys.argv[1]
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.screensaver"), None)
if row is None:
    row = {"id": "vgs.screensaver"}
    rows.append(row)
row.update({"idleEnabled": False, "effect": "print", "frameRate": 30})
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PY
  expect "enabling vgs.screensaver is allowed" ok ipc shell setPluginEnabled vgs.screensaver true
  expect "reload config for the screensaver shot" ok ipc shell reloadConfig
  expect_poll "vgs.screensaver is built" True record_exists vgs.screensaver
  park_pointer
  expect "starting the screensaver for the shot is allowed" ok ipc vgs.screensaver invoke start ''
  expect_poll "the screensaver cover is shown for the shot" 1 layer_count vgs:cover
  sleep 8
  local state mapped
  state="$(ipc smoke statusValues vgs.screensaver | py_reply 'import json,sys; print(json.load(sys.stdin).get("state", {}).get("text", "absent"))')" || state=unreadable
  if [[ $state != Running ]]; then
    fail "screensaver status not Running at capture time: $state"
    return
  fi
  ok "screensaver status is Running at capture time"
  mapped="$(layer_count vgs:cover)" || mapped=unreadable
  if [[ $mapped != 1 ]]; then
    fail "screensaver cover not mapped at capture time: $mapped"
    return
  fi
  ok "screensaver cover is mapped at capture time"
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-$1-cover"
  expect "stopping the screensaver after the shot is allowed" ok ipc vgs.screensaver invoke stop ''
  expect_poll "the screensaver cover is gone after the shot" 0 layer_count vgs:cover
  expect "disabling vgs.screensaver after the shot is allowed" ok ipc shell setPluginEnabled vgs.screensaver false
}

scene_screensaver-lock() { # MODE
  local probe saver locker config="$home/.config/vgshell/shell.json"
  if ! command -v ttfx >/dev/null 2>&1; then
    printf 'sandbox-shots: scene=screensaver-lock mode=%s status=not-measured missing=ttfx\n' "$1"
    unmeasured=$((unmeasured + 1))
    return 0
  fi
  probe="$(plugin_enabled acme.probe)" || probe=unreadable
  saver="$(plugin_enabled vgs.screensaver)" || saver=unreadable
  locker="$(plugin_enabled vgs.lock)" || locker=unreadable
  [[ $probe != True ]] || expect "disabling the probe fixture, which holds lock, is allowed" ok ipc shell setPluginEnabled acme.probe false
  screensaver_lock_settings() { # SCREENSAVER_JSON LOCK_JSON
    python3 - "$config" "$1" "$2" <<'PY'
import json, os, sys
path, saver, lock = sys.argv[1], json.loads(sys.argv[2]), json.loads(sys.argv[3])
doc = json.load(open(path))
rows = doc.setdefault("plugins", [])
for plugin, patch in (("vgs.screensaver", saver), ("vgs.lock", lock)):
    row = next((r for r in rows if r.get("id") == plugin), None)
    if row is None:
        row = {"id": plugin}
        rows.append(row)
    for key, value in patch.items():
        if value is None:
            row.pop(key, None)
        else:
            row[key] = value
with open(path + ".tmp", "w") as out:
    json.dump(doc, out)
os.replace(path + ".tmp", path)
PY
  }
  screensaver_lock_settings '{"idleEnabled": true, "idleSeconds": 2, "effect": "colorshift", "frameRate": 30}' '{"idleLockSeconds": 20, "lockBeforeSleep": false}'
  expect "reload config for the screensaver-lock shots" ok ipc shell reloadConfig
  expect "enabling vgs.screensaver is allowed" ok ipc shell setPluginEnabled vgs.screensaver true
  expect "enabling vgs.lock is allowed" ok ipc shell setPluginEnabled vgs.lock true
  expect_poll "vgs.screensaver is built" True record_exists vgs.screensaver
  expect_poll "vgs.lock is built" True record_exists vgs.lock
  park_pointer
  expect_poll "the idle screensaver maps its cover" 1 layer_count vgs:cover
  # colorshift keeps the art on the canvas and only moves its colours, so
  # every shot shows the art; an animated shot ends within SHOT_SETTLE_S,
  # 5 s, well before the 20 s lock.
  sleep 6
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-lock-$1-running"
  expect_poll "the idle lock is confirmed" '[true, true, true]' lock_core
  sleep 2
  # The tree's cover record, absent on a tree before the secure cover.
  printf 'sandbox-shots: screensaver-lock mode=%s state=locked cover=%s\n' "$1" "$(ipc shell lent | py_reply 'import json,sys; print(json.dumps(json.load(sys.stdin).get("cover")))')"
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-lock-$1-locked"
  hover "$((mon_w / 2))" "$((mon_h / 3))" || fail "the first pointer move under the lock failed"
  sleep 2
  park_pointer
  sleep 1
  SHOT_CHROME_READER=shot_chrome_read SHOT_CHROME_REQUIRE=clean take_raw "screensaver-lock-$1-revealed"
  expect "the probe releases the lock" ok ipc smoke sessionUnlock
  expect_poll "the core holds no lock" '[false, false, true]' lock_core
  screensaver_lock_settings '{"idleEnabled": null, "idleSeconds": null, "effect": null, "frameRate": null}' '{"idleLockSeconds": null, "lockBeforeSleep": null}'
  expect "reload config after the screensaver-lock shots" ok ipc shell reloadConfig
  [[ $saver == True ]] || expect "disabling vgs.screensaver after the shots is allowed" ok ipc shell setPluginEnabled vgs.screensaver false
  [[ $locker == True ]] || expect "disabling vgs.lock after the shots is allowed" ok ipc shell setPluginEnabled vgs.lock false
  [[ $probe != True ]] || expect "re-enabling the probe fixture is allowed" ok ipc shell setPluginEnabled acme.probe true
}

# The setup each scene needs, once each, in the order the scenes first
# need them: the bar draws the launcher's and the panels' widgets, and the
# narrow pass takes every other scene's surfaces again.
setups=()
need_setup() { local s; for s in "${setups[@]}"; do [[ $s == "$1" ]] && return 0; done; setups+=("$1"); }

scene_automations() { # MODE
  local auto_stub="$sandbox/shots-automations"
  local auto_found notif_found
  auto_found="$(plugin_enabled vgs.automations)" || auto_found=unread
  notif_found="$(plugin_enabled vgs.notifications)" || notif_found=unread
  [[ $auto_found == True || $auto_found == False ]] || fail "vgs.automations' enablement is unreadable before the Automations scene: $auto_found"
  [[ $notif_found == True || $notif_found == False ]] || fail "vgs.notifications' enablement is unreadable before the Automations scene: $notif_found"
  automations_stand_ins "$auto_stub"
  if [[ -e $shim/systemd-analyze ]]; then mv -- "$shim/systemd-analyze" "$auto_stub/saved/systemd-analyze"; fi
  printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/systemd-analyze"
  chmod 755 "$shim/systemd-analyze"
  terminal_stand_in
  local auto_engine="$repo/shell/plugins/vgs.automations/bin/automations"
  local shell_path
  shell_path="$(tr '\0' '\n' <"/proc/$shell_qs_pid/environ" | sed -n 's/^PATH=//p')"
  automations_shot() { "${shell_env[@]}" PATH="$shell_path" "$auto_engine" --tree "$repo" "$@"; }
  automation_list_has() { ipc smoke itemTexts window vgs.automations AutomationRow | py_reply 'import json,sys; print(any(row and row[0] == sys.argv[1] for row in json.load(sys.stdin)))' "$1"; }
  automation_list_empty() { ipc smoke itemTexts window vgs.automations AutomationRow | py_reply 'import json,sys; rows=json.load(sys.stdin); print(len(rows) == 0)'; }
  automation_history_count() { automations_shot history "$1" --json | py_reply 'import json,sys; print(len(json.load(sys.stdin)["rows"]))'; }
  # A control below the fold: its scroll area moves, as a wheel would,
  # until it lies in view (the probe's revealText).
  automation_reveal() { local at; at="$(ipc smoke revealText window vgs.automations "$1" "$2")" && [[ -n $at && $at != absent ]]; }
  automation_click() { automation_reveal "$1" "$2" && click_in window:Automations window vgs.automations "$1" "$2"; }
  automation_read() { ipc smoke readInstance window vgs.automations "$1"; }
  # A tree whose judge has every-N-minutes rules draws an every-10-minutes
  # editor; an older tree's engine refuses that rule, so it has no such shot.
  local has_interval_rules=false
  grep -qF -- '"minutely"' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js" && has_interval_rules=true
  # A new automation needs the network where the tree has the requirement;
  # these local commands turn it off.
  local local_net=''
  grep -qF 'requiresNetwork' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js" && local_net='"requiresNetwork":false,'
  local success='{"name":"Shot success","command":"echo success",'"$local_net"'"notifyEveryRun":true,"schedule":{"frequency":"weekly","interval":1,"weekdays":["mon"],"times":["09:00"],"start":"2026-01-05","end":{"type":"never"}}}'
  local failure='{"name":"Shot failure","command":"echo nope >&2; exit 3",'"$local_net"'"notifyEveryRun":true,"schedule":{"frequency":"weekly","interval":1,"weekdays":["fri"],"times":["17:30"],"start":"2026-01-09","end":{"type":"never"}}}'
  local custom='{"name":"Shot custom","command":"printf custom",'"$local_net"'"notifyEveryRun":false,"schedule":{"frequency":"weekly","interval":3,"weekdays":["mon","wed"],"times":["08:30","16:45"],"start":"2026-01-05","end":{"type":"never"}}}'
  automations_shot add --definition "$success" >/dev/null
  automations_shot add --definition "$failure" >/dev/null
  automations_shot add --definition "$custom" >/dev/null
  expect "enabling vgs.automations is allowed" ok ipc shell setPluginEnabled vgs.automations true
  expect_poll "vgs.automations is built" True record_exists vgs.automations
  automation_active_count() { ipc vgs.automations invoke status "" | py_reply 'import json,sys; print(json.load(sys.stdin).get("active", "unset"))'; }
  expect_poll "the service lists the seeded automations" 3 automation_active_count
  expect "the automations window opens" ok ipc shell summon window vgs.automations '{}'
  expect_poll "the automations window maps" 1 window_count Automations
  expect_poll "the automations list shows Shot success" True automation_list_has "Shot success"
  take "automations-$1-list"
  click_in window:Automations window vgs.automations AutomationRow "Shot success" || fail "selecting the success automation failed"
  auto_shot_preview_ready() { ipc smoke readInstance window vgs.automations previewFirst | py_reply 'import json,sys; print(str(json.load(sys.stdin)).isdigit())'; }
  expect_poll "the preset preview has a first occurrence" True auto_shot_preview_ready
  expect "the Automations window's root takes the focus for the preset image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
  take "automations-$1-editor-preset-next"
  if grep -qF 'requiresNetwork' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js"; then
    automation_reveal Switch "Needs internet" || fail "revealing the network requirement failed"
    take "automations-$1-editor-network-off"
  fi
  automation_click Button "Test run" || fail "starting a test run from the editor failed"
  expect_poll "the editor test run reaches history" 1 automation_history_count shot-success
  auto_shot_transcript_ready() { ipc smoke readInstance window vgs.automations testTranscript | py_reply 'import json,sys; print(json.load(sys.stdin) != "")'; }
  expect_poll "the editor shows the test run transcript" True auto_shot_transcript_ready
  expect "the Automations window's root takes the focus for the transcript image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
  take "automations-$1-test-run-transcript"
  automation_click IconButton "Back to automations" || fail "returning to the automations list failed"
  click_in window:Automations window vgs.automations AutomationRow "Shot custom" || fail "selecting the custom automation failed"
  expect_poll "the custom preview has a first occurrence" True auto_shot_preview_ready
  expect "the Automations window's root takes the focus for the custom image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
  take "automations-$1-editor-custom-next"
  # Repeat every's list open under Custom's Every field.
  automation_select_open() { ipc smoke itemValues window vgs.automations Select listOpen | py_reply 'import json,sys; print(str(any(r["listOpen"] for r in json.load(sys.stdin))).lower())'; }
  ipc smoke revealScopedText window vgs.automations Field Every Select weeks >/dev/null || fail "revealing Repeat every failed"
  click_scoped_in window:Automations window vgs.automations Field Every Select weeks || fail "opening Repeat every failed"
  expect_poll "the Repeat every list opens" true automation_select_open
  take_posed "automations-$1-repeat-every-list"
  type_keys -k Escape || fail "closing the Repeat every list failed"
  expect_poll "the Repeat every list closes" false automation_select_open
  automation_click Radio On || fail "showing the end date field failed"
  local date_picker_label="Pick date"
  if tree_has shell/Ui/controls/DateField.qml 'label: "Open calendar"'; then
    date_picker_label="Open calendar"
  fi
  ipc smoke revealScopedText window vgs.automations Field Ends IconButton "$date_picker_label" >/dev/null || fail "revealing the end date's picker failed"
  click_scoped_in window:Automations window vgs.automations Field Ends IconButton "$date_picker_label" || fail "opening the date picker failed"
  automation_date_open() { ipc smoke itemValues window vgs.automations DateField pickerOpen | py_reply 'import json,sys; print(str(any(r["pickerOpen"] for r in json.load(sys.stdin))).lower())'; }
  expect_poll "the date picker opens" true automation_date_open
  take_posed "automations-$1-date-picker"
  type_keys -k Escape || fail "closing the date picker failed"
  expect_poll "the date picker closes" false automation_date_open
  if "$has_interval_rules"; then
    # A tree whose judge has rests gives the rule one of 30 seconds, so its
    # list row and editor draw the rest; an older tree's engine refuses the key.
    local ten_rest=''
    grep -qF -- 'REST_MAX' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js" && ten_rest=',"rest":30'
    local ten='{"name":"Shot every 10 minutes","command":"printf ten",'"$local_net"'"notifyEveryRun":false,"schedule":{"frequency":"minutely","interval":10'"$ten_rest"',"start":"2026-01-05","end":{"type":"never"}}}'
    automations_shot add --definition "$ten" >/dev/null || fail "adding the every-10-minutes automation failed"
    automation_click IconButton "Back to automations" || fail "returning to the list for the every-10-minutes rule failed"
    expect_poll "the automations list shows the every-10-minutes rule" True automation_list_has "Shot every 10 minutes"
    expect "the Automations window's root takes the focus for the every-10-minutes list image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
    take "automations-$1-list-every-10-minutes"
    click_in window:Automations window vgs.automations AutomationRow "Shot every 10 minutes" || fail "selecting the every-10-minutes automation failed"
    expect_poll "the every-10-minutes preview has a first occurrence" True auto_shot_preview_ready
    auto_ten_summary_drawn() { automation_read previewSummary | py_reply 'import json,sys; print(str(json.load(sys.stdin)).startswith("Every 10 minutes"))'; }
    expect_poll "the every-10-minutes summary is drawn" True auto_ten_summary_drawn
    # The editor in two parts: the rule, whose Every field lists steps,
    # then its preview.
    automation_reveal Select 10 || fail "revealing the every-10-minutes rule failed"
    expect "the Automations window's root takes the focus for the every-10-minutes rule image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
    take "automations-$1-editor-every-10-minutes-rule"
    # The preview's summary Label reads the whole rule, its rest included.
    local ten_summary
    ten_summary="$(automation_read previewSummary | py_reply 'import json,sys; print(json.load(sys.stdin))')" || fail "the every-10-minutes summary is unreadable"
    automation_reveal Label "$ten_summary" || fail "revealing the every-10-minutes preview failed"
    expect "the Automations window's root takes the focus for the every-10-minutes preview image" focused ipc smoke invokeInstance window vgs.automations focusInstance ""
    take "automations-$1-editor-every-10-minutes-preview"
  fi
  automations_shot run-now shot-success >/dev/null
  automations_shot run-now shot-failure >/dev/null
  # One run skipped for the network beside the failed one: the records the
  # runner writes for a scheduled run whose names did not resolve yet.
  local auto_skip_runs
  auto_skip_runs="$(automations_shot list --json | py_reply 'import json,sys; print(json.load(sys.stdin)["runsDir"])')" || fail "the runs folder is unreadable for the skipped run"
  python3 - "$auto_skip_runs" <<'PYSKIP' || fail "planting the skipped run failed"
import json, os, sys, time
runs = sys.argv[1]
at = int(time.time() * 1000) - 60000
run = "%d-%d" % (at, os.getpid())
log = os.path.join(runs, "shot-failure@%s.log" % run)
with open(log, "w") as f:
    f.write("# outcome: skipped exit=128 reason=network-dns\n")
rec = {"version": 1, "automation": "shot-failure", "run": run, "name": "Shot failure", "command": "echo nope >&2; exit 3", "directory": os.path.dirname(runs),
       "trigger": "scheduled", "slot": at, "startedAt": at, "transcript": log}
ended = {"endedAt": at + 900, "durationMs": 900, "outcome": "skipped", "exitCode": 128, "signal": None, "reason": "network-dns", "transcriptBytes": os.path.getsize(log),
         "truncated": False, "snippet": "fatal: unable to access 'https://github.com/x/y/': Could not resolve host: github.com"}
for kind, fields in (("started", rec), ("ended", dict(rec, **ended))):
    with open(os.path.join(runs, "shot-failure@%s.%s.json" % (run, kind)), "w") as f:
        json.dump(fields, f)
PYSKIP
  automation_click Label History || fail "opening history failed"
  take "automations-$1-history"
  automation_click Button "Clear history" || fail "asking to clear history failed"
  expect_poll "the clear question shows" '"clear"' automation_read confirmAction
  take "automations-$1-confirm-dialog"
  click_in window:Automations window vgs.automations Button Confirm || fail "confirming history clear failed"
  expect_poll "the history is cleared" 0 automation_history_count shot-success
  take "automations-$1-history-empty-state"
  automations_shot remove shot-success >/dev/null
  automations_shot remove shot-failure >/dev/null
  automations_shot remove shot-custom >/dev/null
  if "$has_interval_rules"; then automations_shot remove shot-every-10-minutes >/dev/null; fi
  expect "the Automations window hides before the empty shot" ok ipc shell hide window vgs.automations
  expect_poll "the Automations window is hidden before the empty shot" 0 window_count Automations
  expect "the empty Automations window opens" ok ipc shell summon window vgs.automations '{}'
  expect_poll "the empty Automations window maps" 1 window_count Automations
  expect_poll "the automations list is empty" True automation_list_empty
  take "automations-$1-empty-state"
  # The production runner owns these waits. Connectivity changes only on
  # the existing private mock; an unavailable attempt uses the sandbox's
  # own session bus, which has no NetworkManager name. No host bus is read.
  if grep -qF 'requiresNetwork' "$tree/shell/plugins/vgs.automations/AutomationsLogic.js"; then
    devices_ready automations-shot || return 1
    local auto_nm_found auto_runs auto_guard auto_due
    auto_nm_found="$("${shell_env[@]}" busctl --system --json=short get-property org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.NetworkManager Connectivity | py_reply 'import json,sys; print(json.load(sys.stdin)["data"])')" || fail "the fixture Connectivity is unreadable"
    automation_connectivity() {
      "${shell_env[@]}" busctl --system call org.freedesktop.NetworkManager /org/freedesktop/NetworkManager org.freedesktop.DBus.Mock UpdateProperties 'sa{sv}' org.freedesktop.NetworkManager 1 Connectivity u "$1"
    }
    automation_pending_state() {
      ipc smoke readInstance window vgs.automations automations | py_reply 'import json,sys; rows=[r for r in json.load(sys.stdin) if r["id"]==sys.argv[1]]; r=rows[0] if rows else {}; p=r.get("pending"); print("none" if p is None else r["state"]+" "+p["trigger"]+" "+p["diagnostic"])' "$1"
    }
    automation_wait_record() {
      ipc smoke readInstance window vgs.automations automations >"$SHOT_DIR/automations-$1-$2-state.json" || fail "the waiting image state is unreadable"
    }
    automation_editor_trigger() { ipc smoke readInstance window vgs.automations draftPending | py_reply 'import json,sys; p=json.load(sys.stdin); print(p["trigger"] if p is not None else "none")'; }
    automation_connectivity 1 || fail "the private mock did not become offline"
    local waiting='{"name":"Shot waiting","command":"printf waiting","requiresNetwork":true,"catchUp":true,"schedule":{"frequency":"daily","interval":1,"times":["09:00"],"start":"2026-01-05","end":{"type":"count","count":1}}}'
    local manual='{"name":"Shot manual","command":"printf manual","requiresNetwork":true,"schedule":{"frequency":"daily","interval":1,"times":["09:00"],"start":"2026-01-05","end":{"type":"never"}}}'
    automations_shot add --definition "$waiting" >/dev/null || fail "the waiting fixture could not be added"
    automations_shot add --definition "$manual" >/dev/null || fail "the manual fixture could not be added"
    auto_runs="$(automations_shot list --json | py_reply 'import json,sys; print(json.load(sys.stdin)["runsDir"])')" || fail "the waiting fixtures runs folder is unreadable"
    auto_guard="${auto_runs%/runs}/guard"
    printf '{"handledThrough":0}\n' >"$auto_guard/shot-waiting.json"
    spawn "$sandbox/automations-shot-scheduled.log" "${shell_env[@]}" PATH="$shell_path" "$auto_engine" --tree "$repo" run --scheduled shot-waiting
    spawn "$sandbox/automations-shot-manual.log" "${shell_env[@]}" PATH="$shell_path" "$auto_engine" --tree "$repo" run --manual shot-manual
    expect_poll "the scheduled waiting row is visible" 'waiting scheduled grace' automation_pending_state shot-waiting
    expect_poll "the manual waiting row is visible" 'waiting manual grace' automation_pending_state shot-manual
    auto_due="$(ipc smoke readInstance window vgs.automations automations | py_reply 'import json,sys; print(next(r["pending"]["dueAt"] for r in json.load(sys.stdin) if r["id"]=="shot-waiting"))')" || fail "the original due time is unreadable"
    automation_wait_record "$1" waiting
    take "automations-$1-waiting-list"
    click_in window:Automations window vgs.automations AutomationRow "Shot manual" || fail "the waiting manual editor did not open"
    expect_poll "the editor reads the manual pending attempt" manual automation_editor_trigger
    take "automations-$1-waiting-editor"
    automation_reveal Switch "Needs internet" || fail "the enabled network requirement was not revealed"
    take "automations-$1-editor-network-on"
    automation_reveal RowAction "Cancel waiting run" || fail "the manual Cancel action was not revealed"
    automation_click RowAction "Cancel waiting run" || fail "the manual waiting run was not cancelled"
    expect_poll "the manual waiting row clears after Cancel" none automation_pending_state shot-manual
    automation_click IconButton "Back to automations" || fail "returning after manual Cancel failed"
    take "automations-$1-cancelled-list"
    automations_shot add --definition "$success" >/dev/null || fail "adding the surrounding success history fixture failed"
    automations_shot add --definition "$failure" >/dev/null || fail "adding the surrounding failure history fixture failed"
    automations_shot run-now shot-success >/dev/null || fail "starting the surrounding success history fixture failed"
    automations_shot run-now shot-failure >/dev/null || fail "starting the surrounding failure history fixture failed"
    automation_click Label History || fail "opening the cancelled run's history failed"
    automation_history_outcomes() {
      ipc smoke itemValues window vgs.automations HistoryRow row.automation,row.outcome | py_reply 'import json,sys; print(json.dumps(sorted([[r["row.automation"],r["row.outcome"]] for r in json.load(sys.stdin)])))'
    }
    expect_poll "History draws the cancelled run with the surrounding finished runs" '[["shot-failure", "failed"], ["shot-manual", "skipped"], ["shot-success", "succeeded"]]' automation_history_outcomes
    automation_read historyRows >"$SHOT_DIR/automations-$1-history-skipped-state.json" || fail "the skipped history image state is unreadable"
    take "automations-$1-history-skipped"
    automation_click Label Automations || fail "returning from the cancelled run's history failed"
    automations_shot remove shot-success >/dev/null || fail "removing the surrounding success history fixture failed"
    automations_shot remove shot-failure >/dev/null || fail "removing the surrounding failure history fixture failed"
    automations_shot cancel shot-waiting >/dev/null || fail "the scheduled fixture was not cancelled"
    automations_shot remove shot-waiting >/dev/null || fail "the scheduled fixture was not removed"
    automations_shot remove shot-manual >/dev/null || fail "the manual fixture was not removed"
    local unavailable='{"name":"Shot unavailable","command":"printf unavailable","requiresNetwork":true,"schedule":{"frequency":"daily","interval":1,"times":["09:00"],"start":"2026-01-05","end":{"type":"never"}}}'
    automations_shot add --definition "$unavailable" >/dev/null || fail "the unavailable fixture could not be added"
    spawn "$sandbox/automations-shot-unavailable.log" "${shell_env[@]}" PATH="$shell_path" DBUS_SYSTEM_BUS_ADDRESS="unix:path=$rt_dir/bus" "$auto_engine" --tree "$repo" run --manual shot-unavailable
    expect_poll "the unavailable manual row is visible" 'waiting manual unavailable' automation_pending_state shot-unavailable
    click_in window:Automations window vgs.automations AutomationRow "Shot unavailable" || fail "the unavailable editor did not open to clear the prior notice"
    automation_click IconButton "Back to automations" || fail "returning to the unavailable list failed"
    automation_wait_record "$1" unavailable
    take "automations-$1-unavailable-list"
    click_in window:Automations window vgs.automations AutomationRow "Shot unavailable" || fail "the unavailable editor did not open"
    take "automations-$1-unavailable-editor-wait"
    automation_reveal Switch "Needs internet" || fail "the unavailable network explanation was not revealed"
    take "automations-$1-unavailable-editor-network"
    automation_click RowAction "Cancel waiting run" || fail "the unavailable wait was not cancelled"
    expect_poll "the unavailable row clears after Cancel" none automation_pending_state shot-unavailable
    automation_click IconButton "Back to automations" || fail "returning after unavailable Cancel failed"
    automations_shot remove shot-unavailable >/dev/null || fail "the unavailable fixture was not removed"
    automation_connectivity "$auto_nm_found" || fail "the private mock Connectivity was not restored"
    printf 'sandbox-shots: automations-wait source=%s mode=%s original-due=%s unavailable=private-bus-with-no-NetworkManager\n' "$capture_source" "$1" "$auto_due"
  fi
  expect "enabling vgs.notifications is allowed" ok ipc shell setPluginEnabled vgs.notifications true
  expect_poll "vgs.notifications is built" True record_exists vgs.notifications
  local ids=()
  ids+=("$(notify Automations "Shot success finished" "Finished in 0 s" '["default", "Open"]' '{"x-vgs-icon": <"circle-check">, "x-vgs-tone": <"success">, "x-vgs-click": <"open">}')")
  ids+=("$(notify Automations "Shot failure failed" "Exit code 3" '["default", "Open"]' '{"x-vgs-icon": <"circle-x">, "x-vgs-tone": <"danger">, "x-vgs-click": <"open">}')")
  expect_poll "automation notifications are on screen" 2 on_screen
  take "automations-$1-notifications"
  for id in "${ids[@]}"; do
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null || fail "closing automation notification $id failed"
  done
  expect "the automation notification history clears" ok notes clear-history
  expect "the Automations window hides after its scene" ok ipc shell hide window vgs.automations
  expect_poll "the Automations window is gone after its scene" 0 window_count Automations
  if [[ $auto_found == False ]]; then
    expect "disabling vgs.automations after its scene is allowed" ok ipc shell setPluginEnabled vgs.automations false
    expect_poll "vgs.automations is gone after its scene" False record_exists vgs.automations
  fi
  if [[ $notif_found == False ]]; then
    expect "disabling vgs.notifications after the Automations scene is allowed" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "vgs.notifications is gone after the Automations scene" False record_exists vgs.notifications
  fi
  if [[ -e $auto_stub/saved/systemd-analyze ]]; then mv -f -- "$auto_stub/saved/systemd-analyze" "$shim/systemd-analyze"; else rm -f -- "$shim/systemd-analyze"; fi
  automations_stand_ins_restore "$auto_stub"
}

# A failed run of the tree's own engine over the stand-ins, then notices
# from fixed run records. Replay the tree's notify-send arguments through
# the sandbox's server so the archived and current cards use their own text.
scene_automation-failure() { # MODE
  local stub="$sandbox/shots-automation-failure-$1" engine="$repo/shell/plugins/vgs.automations/bin/automations"
  local notif_found at id notice example
  notif_found="$(plugin_enabled vgs.notifications)" || notif_found=unread
  [[ $notif_found == True || $notif_found == False ]] || fail "vgs.notifications' enablement is unreadable before the failure scene: $notif_found"
  automations_stand_ins "$stub"
  failure_engine() { "${shell_env[@]}" PATH="$shell_start_path" "$engine" --tree "$repo" "$@"; }
  failure_notice() { # notify-send argv as JSON on stdin
    py_reply 'import json,sys
argv = json.load(sys.stdin)
at = argv.index("--")
opts, text = argv[:at], argv[at + 1:]
app = next(a.split("=", 1)[1] for a in opts if a.startswith("--app-name="))
urgency = {"low": 0, "normal": 1, "critical": 2}[next(a.split("=", 1)[1] for a in opts if a.startswith("--urgency="))]
hints = ["\"urgency\": <byte %d>" % urgency]
for a in opts:
    if a.startswith("--hint=string:"):
        name, value = a[len("--hint=string:"):].split(":", 1)
        hints.append("%s: <%s>" % (json.dumps(name), json.dumps(value, ensure_ascii=False)))
print(json.dumps([app, text[0], text[1], "{" + ", ".join(hints) + "}"]))'
  }
  failure_last_notice() {
    [[ -f $stub/notify-send.calls ]] || { echo absent; return; }
    tail -n 1 -- "$stub/notify-send.calls" | failure_notice
  }
  failure_summary() { failure_last_notice | py_reply 'import json,sys; t=sys.stdin.read().strip(); print(json.loads(t)[1] if t.startswith("[") else t)'; }
  failure_send() { # NOTICE: keep the multiline body in one gdbus argument
    local -a args=()
    mapfile -t args < <(py_reply 'import json,sys
app, summary, body, hints = json.load(sys.stdin)
print(*(json.dumps(s, ensure_ascii=False) for s in (app, summary, body)), hints, sep="\n")' <<<"$1")
    [[ ${#args[@]} -eq 4 ]] || return 1
    notify "${args[0]}" "${args[1]}" "${args[2]}" '[]' "${args[3]}"
  }
  failure_close() {
    "${shell_env[@]}" gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
      --method org.freedesktop.Notifications.CloseNotification "$1" >/dev/null
  }
  failure_fixture() { # CASE
    "${shell_env[@]}" TZ=UTC "$node_bin" - "$repo" "$1" "$stub/run.log" <<'JS'
const path = require("node:path");
const [repo, example, transcript] = process.argv.slice(2);
const { load } = require(path.join(repo, "bin/lib/qml-library.js"));
const Duration = load(path.join(repo, "shell/Commons/Duration.js"));
const logic = load(path.join(repo, "shell/plugins/vgs.automations/AutomationsLogic.js"), { "qs.Commons 1.0": { Duration } });
const since = Date.UTC(2026, 0, 5, 7);
const startedAt = Date.UTC(2026, 0, 5, 9);
const durationMs = 4000;
const record = { transcript, startedAt, durationMs, endedAt: startedAt + durationMs, signal: null };
const streak = { notice: null, failures: 2, since, alertedAt: since + durationMs };
const cases = {
    // Notify every run lets a same-day failure end its start notice.
    "repeat-failure": [true, { ...record, outcome: "failed", snippet: "Fetching origin\nrefused: Local edits block the update." }, streak],
    recovery: [false, { ...record, outcome: "succeeded", snippet: "Fetching origin\nUpdated 3 files." }, streak],
    success: [true, { ...record, outcome: "succeeded", snippet: "" }, null]
};
const [notifyEveryRun, ended, before] = cases[example];
const notice = logic.notificationFor("end", { name: "Pull dotfiles", notifyEveryRun }, ended, before);
if (notice === null) throw new Error("No automation notification for " + example);
console.log(JSON.stringify(logic.notifySendArgs(notice, null)));
JS
  }
  failure_pills() {
    ipc smoke "$1" vgs.notifications CardSlot summary,actions | py_reply 'import json,sys
rows = json.load(sys.stdin)
print(json.dumps(next(([a["label"] for a in v["actions"]] for _, _, v in rows if v["summary"] == sys.argv[1]), None)))' "Pull dotfiles failed"
  }
  local local_net=''
  grep -qF 'requiresNetwork' "$repo/shell/plugins/vgs.automations/AutomationsLogic.js" && local_net='"requiresNetwork":false,'
  local definition='{"name":"Pull dotfiles","command":"echo Fetching origin; echo \"refused: local edits on paths the update changes: docs/hosts/px13.md\" >&2; exit 1",'"$local_net"'"notifyEveryRun":false,"schedule":{"frequency":"daily","interval":1,"times":["07:00"],"start":"2026-01-05","end":{"type":"never"}}}'
  failure_engine add --definition "$definition" >/dev/null || fail "the failing automation could not be added"
  expect "enabling vgs.notifications for the failure scene is allowed" ok ipc shell setPluginEnabled vgs.notifications true
  expect_poll "vgs.notifications is built for the failure scene" True record_exists vgs.notifications
  expect "failure notifications are not silenced" off notes silence off
  failure_engine run-now pull-dotfiles >/dev/null || fail "the failing automation's run did not start"
  expect_poll "the failed run sent its notification" "Pull dotfiles failed" failure_summary
  notice="$(failure_last_notice)" || fail "the failed run's notification is unreadable"
  id="$(failure_send "$notice")" || fail "sending the failed run's notification failed"
  expect_poll "the failed run's toast is on screen" 1 on_screen
  at="$(card_centre "Pull dotfiles failed")" || at=""
  if [[ -n $at ]]; then
    # shellcheck disable=SC2086
    hover $at || fail "the hover over the failed run's toast failed"
    expect_poll "the failed run's toast reports the pointer" True card_hovered "Pull dotfiles failed"
    printf 'sandbox-shots: automation-failure mode=%s toast-actions=%s\n' "$1" "$(failure_pills layerItems)"
    take_posed "automation-failure-$1-toast"
  else
    fail "the failed run's toast has no card"
  fi
  park_pointer
  expect "the inbox opens on the failed run" ok notes inbox
  expect_poll "the panel is the inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "automation-failure-$1-inbox"
  type_keys -k Right || fail "moving to the failed run's first action failed"
  # The arrow key draws the focus ring on the action, which this shot shows.
  take_posed "automation-failure-$1-inbox-action"
  expect "the inbox closes after the failure scene" ok notes close
  failure_close "$id" || fail "closing the failed run's notification failed"
  expect_poll "the failed run's toast leaves" 0 on_screen
  for example in repeat-failure recovery success; do
    notice="$(failure_fixture "$example" | failure_notice)" || { fail "the $example notification is unreadable"; break; }
    id="$(failure_send "$notice")" || { fail "sending the $example notification failed"; break; }
    expect_poll "the $example toast is on screen" 1 on_screen
    take "automation-failure-$1-$example"
    failure_close "$id" || { fail "closing the $example notification failed"; break; }
    expect_poll "the $example toast leaves" 0 on_screen
  done
  expect "the failure scene's history clears" ok notes clear-history
  failure_engine remove pull-dotfiles >/dev/null || fail "the failing automation was not removed"
  if [[ $notif_found == False ]]; then
    expect "disabling vgs.notifications after the failure scene is allowed" ok ipc shell setPluginEnabled vgs.notifications false
    expect_poll "vgs.notifications is gone after the failure scene" False record_exists vgs.notifications
  fi
  automations_stand_ins_restore "$stub"
}

# The googledrive scene stages each state through vgs.google-drive's own
# runner, bin/google-drive, and plants no status: the plugin's
# GoogleDriveLogic.js, run under node, reads the values the service
# published and names the state, which each state's shots wait for.
# scripts/test-google-drive-scene.js holds the scene to that rule.
# cs_code FIELD...: what GoogleDriveLogic.js makes of the published values,
# one word per FIELD: cause, the headline's cause; kind, the last error's
# kind or none; hidden, whether the bar widget hides; paused, whether
# every pair is paused.
cs_code() {
  ipc vgs.google-drive invoke status "" | node -e '
const [lib, logic, textList, ...fields] = process.argv.slice(1);
const text = require("fs").readFileSync(0, "utf8");
let cloud;
try { cloud = JSON.parse(text).cloud; } catch (e) { console.log("unreadable=" + text.trim().slice(0, 80)); process.exit(1); }
if (cloud === undefined || cloud === null) { console.log("unpublished"); process.exit(0); }
const { load } = require(lib);
// A captured tree need not ship bindings its logic never imports.
const modules = { get "qs.Commons 1.0"() { return { TextList: load(textList) }; } };
const L = load(logic, modules), now = Date.now();
const read = { cause: L.headline(cloud, now).cause, kind: cloud.lastError === null ? "none" : cloud.lastError.kind, hidden: L.widgetView(cloud, now).hidden, paused: cloud.paused };
console.log(fields.map(f => String(read[f])).join(" "));' "$tree/bin/lib/qml-library.js" "$tree/shell/plugins/vgs.google-drive/GoogleDriveLogic.js" "$repo/shell/Commons/TextList.js" "$@"
}
# cs_panel_shown: `shown` while the Google Drive popover is up, else
# `hidden`. cs_notes_line: the line the popover's notes fold into, "" with
# none.
cs_panel_shown() {
  local box
  box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || return
  [[ $box != absent ]] && echo shown || echo hidden
}
cs_notes_line() { ipc smoke readInstance panel vgs.google-drive review | python3 -c 'import json,sys; print(json.load(sys.stdin)["notesLine"])'; }
# cs_gone_row MODE STATE: the last note's file taken away from this
# computer and its name clicked, as a file deleted between syncs is, then
# the popover as that click leaves it, and the file back. A tree that
# answers the click on the row keeps the popover open; one that does not
# closes it, so the popover is opened again for the caller to hide.
cs_gone_row() {
  local m="$1" s="$2" file name rect x y n box
  file="$(ipc smoke readInstance panel vgs.google-drive review | python3 -c 'import json,sys; notes=[r for r in json.load(sys.stdin)["notes"] if r["file"] is not None]; print(notes[-1]["file"] if notes else "")')" || file=""
  if [[ -z $file ]]; then fail "googledrive scene: the popover holds no note with a file ($s)"; return; fi
  name="${file##*/}"
  mv -- "$file" "$file.away" || { fail "googledrive scene: $file could not be taken away"; return; }
  rect="$(ipc smoke itemGeometry panel vgs.google-drive LinkText "$name")" || rect=absent
  if [[ $rect == \[* ]]; then
    read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$rect")
    hover "$((x + 1))" "$y" && click "$x" "$y" || fail "the click on the gone file's name failed ($s)"
    for n in $(seq 1 30); do
      [[ $(cs_panel_shown) == hidden || $(ipc smoke readInstance panel vgs.google-drive goneFiles 2>/dev/null) == \[\"* ]] && break
      sleep 0.2
    done
    # The row's new line grows the body below the fold the scroll left.
    ipc smoke scrollTo panel vgs.google-drive 1000000 >/dev/null 2>&1 || true
    sleep 0.6
    take "googledrive-$m-$s-popover-gone"
    box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || box=absent
    [[ $box != \[* ]] || record_item "googledrive-$m-$s-popover-gone" "$box"
  else
    fail "the gone file's name is not drawn ($s): $rect"
  fi
  mv -- "$file.away" "$file"
  if [[ $(cs_panel_shown) == hidden ]]; then
    click_centre "$(bar_key)" vgs.google-drive || fail "the click on Google Drive's icon failed after the gone file ($s)"
    expect_poll "the popover opens again after the gone file ($s)" shown cs_panel_shown
  fi
}
# cs_popover MODE STATE: the popover a click on the bar icon opens,
# anchored under it, then, while it holds notes, with them unfolded by a
# click on their line, and at its end when it scrolls then. Each image is
# the popover's box.
cs_popover() {
  local m="$1" s="$2" box notes notes_open rect x y at
  click_centre "$(bar_key)" vgs.google-drive || { fail "the click on Google Drive's icon failed ($s)"; return; }
  expect_poll "the click on the icon opens the Google Drive popover ($s)" shown cs_panel_shown
  summon_drawn panel vgs.google-drive || fail "the Google Drive popover never drew ($s)"
  take "googledrive-$m-$s-popover"
  box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || box=absent
  record_item "googledrive-$m-$s-popover" "$box"
  notes="$(cs_notes_line)" || notes=""
  if [[ -n $notes ]]; then
    rect="$(ipc smoke itemGeometry panel vgs.google-drive "$notes_row" "$notes")" || rect=absent
    if [[ $rect == \[* ]]; then
      read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$rect")
      hover "$((x + 1))" "$y" && click "$x" "$y" || fail "the click on the notes line failed ($s)"
      expect_poll "the notes line unfolds the notes ($s)" true ipc smoke readInstance panel vgs.google-drive notesOpen
      if notes_open="$(ipc smoke readInstance panel vgs.google-drive notesOpen)" && [[ $notes_open == true ]]; then
        take "googledrive-$m-$s-popover-notes"
        box="$(ipc smoke instanceGeometry panel vgs.google-drive)" || box=absent
        record_item "googledrive-$m-$s-popover-notes" "$box"
        # The probe's reply is [contentY, contentHeight, height].
        at="$(ipc smoke scrollTo panel vgs.google-drive 1000000)" || at=""
        if [[ $at != \[* ]]; then
          fail "the Google Drive popover did not scroll ($s): ${at:-no reply}"
        elif [[ $at != \[0,* ]]; then
          take "googledrive-$m-$s-popover-notes-end"
          record_item "googledrive-$m-$s-popover-notes-end" "$box"
        fi
        [[ $s != 8-one-needs ]] || cs_gone_row "$m" "$s"
      fi
    else
      fail "the popover's notes line is not drawn ($s): $rect"
    fi
  fi
  expect "the Google Drive popover hides ($s)" ok ipc shell hide panel vgs.google-drive
  expect_poll "the Google Drive popover is gone ($s)" hidden cs_panel_shown
}
# cs_shots MODE STATE CAUSE [KIND]: once the code reads the published
# values as CAUSE, and the last error as KIND when given, the bar with
# the widget, its tooltip and its popover unless the code hides it, and
# every screen of the Google Drive page's Settings, Setup and Details
# tabs, each image named for its tab.
cs_shots() {
  local m="$1" s="$2" want="$3" fields=(cause) hidden box name f tab at
  if [[ $# -gt 3 ]]; then want+=" $4"; fields+=(kind); fi
  expect "Google Drive reads its record again ($s)" ok ipc vgs.google-drive invoke refresh ""
  expect_poll "Google Drive's code reads the published values as $s" "$want" cs_code "${fields[@]}"
  hidden="$(cs_code hidden)"
  expect_poll "the Google Drive widget is shown as its code decides ($s)" "$([[ $hidden == true ]] && echo false || echo true)" ipc smoke readInstance "$(bar_key)" vgs.google-drive visible
  if [[ $hidden == false ]]; then
    take "googledrive-$m-$s-bar"
    box="$(ipc smoke instanceGeometry "$(bar_key)" vgs.google-drive)" || box=absent
    record_item "googledrive-$m-$s-bar" "$box"
    if hover_widget "the pointer rests on Google Drive's widget ($s)" vgs.google-drive; then
      expect_poll "Google Drive's tooltip opens ($s)" true tooltip_opened vgs.google-drive
      take_posed "googledrive-$m-$s-bar-tooltip"
    fi
    park_pointer
    cs_popover "$m" "$s"
  fi
  expect "the Settings window opens ($s)" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps ($s)" 1 settings_count
  for tab in settings setup details; do
    plugin_page_shots "$m" vgs.google-drive "googledrive-$m-$s-page-$tab" "$tab"
  done
  # With keys stored, the Setup tab's guide and key links, each under the
  # pointer; its page-setup shot is their rest.
  if [[ $s == 3-no-pair ]]; then
    settings_setup
    at="$(ipc smoke scrollTo "$settings_kind" vgs.settings 0)" && [[ $at == "["* ]] || fail "the Google Drive Setup tab did not scroll to its top: ${at:-no reply}"
    link_hover_shot "googledrive-$m-$s-page-setup-hover-guide" "Open the step-by-step guide"
    link_hover_shot "googledrive-$m-$s-page-setup-hover-replace" Replace
    link_focus_shot "googledrive-$m-$s-page-setup-focus-guide" "Open the step-by-step guide"
    link_focus_shot "googledrive-$m-$s-page-setup-focus-replace" Replace
  fi
  box="$(one_window Plugins)"
  for f in "$SHOT_DIR/googledrive-$m-$s-page"*.png; do
    name="${f##*/}"
    record_item "${name%.png}" "$box"
  done
  settings_close
}
# Every state VGS-1314 sheets, over a local rclone remote that `block`
# holds inside its copy and `fail` fails, and a keyring stand-in with one
# file per account, under secrets/ for the plugin's service and
# old-secrets/ for the service of its name before the rename: no
# credential, keyring or Drive call. A token's file
# holds a stand-in account address on its second line. rclone's local
# backend lists no object ID, and the runner tells a Drive rename from a
# Drive deletion only by the ID its baseline holds (bin/google-drive
# classifyBeforeCopy), so the stand-in's listing gives each file its inode
# as its ID: a rename keeps it, as a rename on Drive keeps the object's ID.
scene_googledrive() { # MODE
  local m="$1" cs="$sandbox/googledrive-$1" host_rclone host_node drive runner pairs_file cs_two_way=false
  if tree_has shell/plugins/vgs.google-drive/manifest.json '"twoWaySync"'; then cs_two_way=true; fi
  # The node binary itself: a version manager's shim on PATH may not run
  # under the runner's environment, which the stand-in inherits.
  host_node="$(node -e 'process.stdout.write(process.execPath)')" || { fail "googledrive scene: node missing"; return; }
  if ! host_rclone="$(command -v rclone)"; then
    printf 'sandbox-shots: scene=googledrive mode=%s status=not-measured missing=rclone\n' "$m"
    unmeasured=$((unmeasured + 1))
    return 0
  fi
  if [[ -e $shim/rclone ]]; then fail "googledrive scene: $shim/rclone exists"; return; fi
  drive="$cs/drive"
  mkdir -p -- "$cs/secrets" "$cs/old-secrets" "$drive/Documents/Taxes" "$home/googledrive-$m/inbox/agent-uploads"
  automations_stand_ins "$cs/systemd"
  cat >"$shim/rclone" <<SH
#!/usr/bin/env bash
export RCLONE_CONFIG_VGSDRIVE_TYPE=local
unset RCLONE_CONFIG_VGSDRIVE_CLIENT_ID RCLONE_CONFIG_VGSDRIVE_CLIENT_SECRET RCLONE_CONFIG_VGSDRIVE_TOKEN RCLONE_CONFIG_VGSDRIVE_SCOPE
if [[ -f "$cs/block" ]]; then for _ in \$(seq 1 300); do [[ -f "$cs/release" ]] && break; sleep 0.2; done; fi
if [[ -f "$cs/fail" ]]; then echo "Failed to copy: stand-in sync error" >&2; exit 1; fi
# While \`refuse\` exists, Google refuses the stored sign-in, in the words
# of Google's OAuth error code, which rclone repeats.
if [[ -f "$cs/refuse" ]]; then echo 'couldn'"'"'t fetch token: oauth2: "invalid_grant" "Token has been expired or revoked."' >&2; exit 1; fi
cd "$drive" || exit 9
# While \`unreadable\` names files of the Documents folder, one a line, its
# download copies the rest, then prints rclone v1.75.1's lines for files it
# could not open and for each name \`doubled\` says Drive holds twice, and
# exits 1 as rclone did.
if [[ -f "$cs/unreadable" && \${3:-} == copy && \${5:-} == vgsdrive:Documents ]]; then
  mapfile -t gone <"$cs/unreadable"
  mapfile -t twice <"$cs/doubled"
  skip=()
  for rel in "\${gone[@]}"; do skip+=(--exclude "/\$rel"); done
  "$host_rclone" "\$@" "\${skip[@]}" || exit 9
  why="failed to open source object: can't read dangling shortcut"
  for n in 1 2 3; do
    for rel in "\${twice[@]}"; do printf '2026/10/13 00:03:27 NOTICE: %s: Duplicate object found in source - ignoring\\n' "\$rel" >&2; done
    for rel in "\${gone[@]}"; do printf '2026/10/13 00:04:59 ERROR : %s: Failed to copy: %s\\n' "\$rel" "\$why" >&2; done
    printf '2026/10/13 00:04:59 ERROR : Attempt %s/3 failed with %s errors and: %s\\n' "\$n" "\${#gone[@]}" "\$why" >&2
  done
  printf '2026/10/13 00:04:59 NOTICE: Failed to copy with %s errors: last error was: %s\\n' "\${#gone[@]}" "\$why" >&2
  exit 1
fi
list= remote=
for a in "\$@"; do
  case "\$a" in
    lsjson) list=1 ;;
    vgsdrive:*) remote="\${a#vgsdrive:}" ;;
  esac
done
# Local admission listings already describe their own root. Only Drive
# listings need the fixture's object IDs.
[[ -n \$list && \$* == *vgsdrive:* ]] || exec "$host_rclone" "\$@"
# A folder's read-only listing with Drive's owner metadata answers the
# stand-in copies of its doubled names: a local folder holds one file a
# name, and the local backend names no owner.
for a in "\$@"; do
  if [[ \$a == --drive-metadata-owner && -f "$cs/copies/\$remote.json" ]]; then cat -- "$cs/copies/\$remote.json"; exit 0; fi
done
listing="\$("$host_rclone" "\$@")" || exit
printf '%s' "\$listing" | "$host_node" -e '
const fs = require("fs"), path = require("path"), dir = process.argv[1];
const items = JSON.parse(fs.readFileSync(0, "utf8"));
for (const item of items) item.ID = String(fs.statSync(path.join(dir, item.Path)).ino);
process.stdout.write(JSON.stringify(items));' "$drive/\$remote"
SH
  chmod 755 "$shim/rclone"
  sentinel_stand_over "$shim/secret-tool" <<SH
#!/usr/bin/env bash
store=
case "\${3:-}" in
  vgs-google-drive) store="$cs/secrets" ;;
  vgs-cloud-sync) store="$cs/old-secrets" ;;
esac
if [[ \${1:-} == search && -n \$store && \$# -eq 5 ]]; then
  if [[ -f "\$store/\$5" ]]; then
    printf '[/1]\\nlabel = VGS %s\\nsecret = %s\\n' "\$5" "\$(head -n1 "\$store/\$5")"
    printf 'attribute.service = %s\\nattribute.account = %s\\n' "\$3" "\$5" >&2
    u="\$(sed -n 2p "\$store/\$5")"; [[ -z \$u ]] || printf 'attribute.user = %s\\n' "\$u" >&2
  fi
  exit 0
fi
if [[ \${1:-} == clear && \${2:-} == service && -n \$store && \${4:-} == account && \$# -eq 5 ]]; then
  if [[ -f "\$store/\$5" ]]; then rm -f -- "\${store:?}/\$5"; exit 0; fi
  exit 1
fi
if [[ \${1:-} == store ]]; then
  shift
  [[ \${1:-} == --label=* ]] && shift
  account= user= service=
  while [[ \$# -gt 1 ]]; do
    case "\$1" in
      service) service="\$2" ;;
      account) account="\$2" ;;
      user) user="\$2" ;;
    esac
    shift 2
  done
  if [[ -n \$account && \$service == vgs-google-drive ]]; then
    secret="\$(cat)"
    printf '%s\\n' "\$secret" >"$cs/secrets/\$account"
    [[ -z \$user ]] || printf '%s\\n' "\$user" >>"$cs/secrets/\$account"
    exit 0
  fi
fi
case "\${1:-}" in search) exit 0 ;; lookup) exit 1 ;; esac
exit 1
SH
  csr() { env -i HOME="$home" PATH="$shell_start_path" LANG=C.UTF-8 XDG_RUNTIME_DIR="$rt_dir" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" XDG_DATA_HOME="$home/.local/share" VGS_TUI_LIB="$cs/confirmation-fixture.sh" node "$tree/shell/plugins/vgs.google-drive/bin/google-drive" "$@" >>"$SHOT_DIR/googledrive-$m-runner.log" 2>>"$SHOT_DIR/googledrive-$m-runner.err"; }
  cs_route() { env -i HOME="$home" PATH="$shell_start_path" LANG=C.UTF-8 XDG_RUNTIME_DIR="$rt_dir" XDG_CONFIG_HOME="$home/.config" XDG_STATE_HOME="$home/.local/state" XDG_DATA_HOME="$home/.local/share" node "$tree/shell/plugins/vgs.google-drive/bin/google-drive" status | "$host_node" -e 'const s=JSON.parse(require("fs").readFileSync(0,"utf8")); console.log(String(s.twoWaySync));'; }
  cs_setting() {
    expect "Google Drive Settings opens for its mode" ok ipc shell summon "$settings_kind" vgs.settings '{}'
    expect_poll "Google Drive Settings maps for its mode" 1 settings_count
    expect "Google Drive opens its actual Settings page" ok ipc smoke invokeInstance window vgs.settings openPlugin vgs.google-drive
    expect "Google Drive Settings writes the selected mode" ok ipc smoke invokeInstanceArgs window vgs.settings writeSetting "{\"args\":[\"vgs.google-drive\",\"twoWaySync\",$1]}"
    expect_poll "Google Drive service receives its Settings mode" "$1" ipc smoke readInstance service vgs.google-drive twoWaySync
    expect_poll "Google Drive runner mirrors its Settings mode" "$1" cs_route
    printf 'Settings/Google Drive twoWaySync=%s runner-mirror=%s\n' "$1" "$(cs_route)" >>"$SHOT_DIR/googledrive-$m-fixture.log"
    settings_close
  }
  # How many paths of the old layout remain, and whether the units under
  # the plugin's own name are installed.
  cs_old_layout() {
    local p left=0 units=absent
    for p in "$home/.config/vgshell/cloud-sync" "$home/.local/state/vgshell/cloud-sync" "$home/.local/share/vgshell/cloud-sync" \
      "$home/.config/systemd/user/vgs-cloud-sync.service" "$home/.config/systemd/user/vgs-cloud-sync.timer" "$cs"/old-secrets/*; do
      [[ -e $p ]] && left=$((left + 1))
    done
    [[ -f $home/.config/systemd/user/vgs-google-drive.service && -f $home/.config/systemd/user/vgs-google-drive.timer ]] && units=installed
    printf '%s %s\n' "$left" "$units"
  }
  cs_keys() {
    local a
    for a in client-id client-secret; do printf 'stand-in\n' >"$cs/secrets/$a"; done
    printf '{"access_token":"x","refresh_token":"y"}\na.person@example.com\n' >"$cs/secrets/token"
  }
  # One pair's Drive folder carries its name and one's does not, so the
  # shots show both forms of a pair's second line.
  cs_pairs() {
    csr pair-add --definition "{\"id\":\"documents\",\"label\":\"Documents\",\"remote\":\"Documents\",\"local\":\"$home/googledrive-$m/Drive/Documents\"}" || fail "googledrive scene: pair documents"
    csr pair-add --definition "{\"id\":\"uploads\",\"label\":\"Agent uploads\",\"remote\":\"VGS/Uploads\",\"local\":\"$home/googledrive-$m/inbox/agent-uploads\"}" || fail "googledrive scene: pair uploads"
  }
  printf 'Return filed.\n' >"$drive/Documents/Taxes/2025 return.pdf"
  printf '# Notes\n' >"$drive/Documents/notes.md"
  printf 'budget\n' >"$drive/Documents/budget.xlsx"
  printf 'report\n' >"$home/googledrive-$m/inbox/agent-uploads/report.md"
  expect "Google Drive is enabled for its images" ok ipc shell setPluginEnabled vgs.google-drive true
  expect "Google Drive's widget is placed for its images" ok ipc shell setPluginPlaced vgs.google-drive true
  if [[ $cs_two_way == true ]]; then cs_setting true; fi
  csr status || fail "googledrive scene: first status"

  # Nothing installed, no folder pair, no key. A tree whose first folder
  # pair installs the hourly sync reads no folder pair; an earlier one
  # reads the hourly sync as not set up.
  if tree_has shell/plugins/vgs.google-drive/manifest.json '"setupGuide"'; then
    cs_shots "$m" 1-first-run no-pairs
  else
    cs_shots "$m" 1-first-run not-set-up
  fi
  # Hourly sync on and two folder pairs, no key or sign-in.
  csr install || fail "googledrive scene: install"
  cs_pairs
  csr run || true
  cs_shots "$m" 2-no-keys authorization-required credential-absent
  # Keys and sign-ins stored, no folder pair.
  cs_keys
  csr pair-remove documents || fail "googledrive scene: remove documents"
  csr pair-remove uploads || fail "googledrive scene: remove uploads"
  csr status || fail "googledrive scene: status without pairs"
  cs_shots "$m" 3-no-pair no-pairs
  # Both pairs synced, nothing to review.
  cs_pairs
  if [[ $cs_two_way == true ]]; then
    expect_poll "the new product starts with default On" true cs_route
    csr run && fail "googledrive scene: uninitialized default On ran successfully"
    cs_shots "$m" 12-default-on initialization-required
    cs_setting false
  fi
  csr run || fail "googledrive scene: first run"
  cs_shots "$m" 4-empty-review idle none
  csr pause || fail "googledrive scene: pause"
  cs_shots "$m" 5-paused paused
  csr resume || fail "googledrive scene: resume"
  # A run held inside its copy.
  rm -f -- "$cs/release"; : >"$cs/block"
  ( csr run ) &
  runner=$!
  cs_shots "$m" 6-syncing running
  : >"$cs/release"
  wait "$runner" || true
  rm -f -- "$cs/block" "$cs/release"
  : >"$cs/fail"
  csr run || true
  cs_shots "$m" 7-error error
  rm -f -- "$cs/fail"
  # Google refuses the stored sign-in; the next run signs in again.
  : >"$cs/refuse"
  csr run || true
  cs_shots "$m" 7-signed-out authorization-required authorization-refused
  rm -f -- "$cs/refuse"
  # Set up, with a change on both sides, a local deletion, a Drive
  # deletion and a Drive rename to a long name to review.
  printf '# Notes, edited here\n' >"$home/googledrive-$m/Drive/Documents/notes.md"
  touch -d '2000-01-01T00:00:00Z' -- "$home/googledrive-$m/Drive/Documents/notes.md"
  rm -f -- "$drive/Documents/budget.xlsx"
  printf '# Notes, edited on Drive\n' >"$drive/Documents/notes.md"
  rm -f -- "${home:?}/googledrive-$m/Drive/Documents/Taxes/2025 return.pdf"
  mv -- "$drive/VGS/Uploads/report.md" "$drive/VGS/Uploads/October-planning-meeting-report-with-every-agent-task-its-owner-and-its-due-date.md"
  csr run || fail "googledrive scene: review run"
  cs_shots "$m" 8-review needs-you
  if [[ $cs_two_way == true ]]; then
    # The retained Off copy history stays copy history when Settings
    # selects On. Only the explicit equal-set action establishes bisync.
    cs_setting true
    csr run && fail "googledrive scene: On reused a copy baseline"
    cs_shots "$m" 13-on-copy-history initialization-required
    local root remote local_root n pair
    for pair in documents uploads; do
      if [[ $pair == documents ]]; then remote="$drive/Documents"; local_root="$home/googledrive-$m/Drive/Documents"
      else remote="$drive/VGS/Uploads"; local_root="$home/googledrive-$m/inbox/agent-uploads"; fi
      for root in "$remote" "$local_root"; do
        printf 'access\n' >"$root/RCLONE_TEST"
        for n in {1..8}; do printf 'neutral %s\n' "$n" >"$root/neutral-$n.txt"; done
      done
    done
    local confirmation="$cs/confirmation"
    mkdir -p -- "$confirmation"
    [[ ! -e $confirmation/gum && ! -L $confirmation/gum ]] || { fail "googledrive scene: fake gum path already occupied"; return; }
    printf '%s\n' 'vgs_tui_confirm() { gum confirm "$2" -- "$1"; }' >"$cs/confirmation-fixture.sh"
    cat >"$confirmation/gum" <<'SH'
#!/usr/bin/env bash
[[ $1 == confirm && $2 == --default=false ]] || exit 2
exit 0
SH
    chmod 755 "$confirmation/gum"
    # The existing device gum stays on the shell's PATH. Only these declared
    # confirmation phases see the scratch answer, scoped to their subshell.
    (
      shell_start_path="$confirmation:$shell_start_path"
      csr initialize --pair documents
    ) || fail "googledrive scene: documents initialization"
    (
      shell_start_path="$confirmation:$shell_start_path"
      csr initialize --pair uploads
    ) || fail "googledrive scene: uploads initialization"
    rm -- "$home/googledrive-$m/Drive/Documents/Taxes/2025 return.pdf"
    rm -- "$drive/Documents/budget.xlsx"
    mv -- "$drive/Documents/notes.md" "$drive/Documents/renamed-notes.md"
    csr run || fail "googledrive scene: initialized ordinary On"
    cs_shots "$m" 14-two-way-recovery needs-you
    cs_setting false
  fi
  # A legal folder as the owner met it (VGS-1727): two dangling shortcuts
  # the download cannot open, and names Drive holds twice, two in copies
  # the user owns that are the same, one in copies the user owns that
  # differ and one in copies a colleague owns. A runner that reads rclone's
  # lines for them ends the pair synced with the files to review; one that
  # does not ends it as a failed sync. The folder's listing gives each
  # copy's size, md5 and owner.
  mkdir -p -- "$drive/Documents/Legal" "$cs/copies/Documents"
  for f in "Power of attorney.pdf" "Trust deed.pdf" "NDA signed.pdf" "Lease 2026.pdf" "Retainer agreement.docx" "Court filing.pdf"; do
    printf '%s\n' "$f" >"$drive/Documents/Legal/$f"
  done
  printf '%s\n' "Legal/Power of attorney.pdf" "Legal/Trust deed.pdf" >"$cs/unreadable"
  printf '%s\n' "Legal/NDA signed.pdf" "Legal/Lease 2026.pdf" "Legal/Retainer agreement.docx" "Legal/Court filing.pdf" >"$cs/doubled"
  node -e '
const copy = (name, md5, size, owner) => ({ Path: name, Name: name, Size: size, MimeType: "application/pdf", ModTime: "2026-09-01T10:00:00Z", IsDir: false, Hashes: { md5 }, Metadata: { owner } });
const me = "a.person@example.com", colleague = "counsel@example.com";
process.stdout.write(JSON.stringify([
  copy("NDA signed.pdf", "1".repeat(32), 1024, me), copy("NDA signed.pdf", "1".repeat(32), 1024, me),
  copy("Lease 2026.pdf", "2".repeat(32), 1024, me), copy("Lease 2026.pdf", "2".repeat(32), 1024, me),
  copy("Retainer agreement.docx", "a".repeat(32), 1024, me), copy("Retainer agreement.docx", "b".repeat(32), 2048, me),
  copy("Court filing.pdf", "3".repeat(32), 1024, colleague), copy("Court filing.pdf", "3".repeat(32), 1024, colleague)
]));' >"$cs/copies/Documents/Legal.json"
  csr run || true
  if tree_has shell/plugins/vgs.google-drive/bin/google-drive '"unreadable-on-drive"'; then
    cs_shots "$m" 8-unreadable needs-you
  else
    cs_shots "$m" 8-unreadable error
  fi
  # The user fixed two of them in Google Drive: one shortcut opens its file
  # again, and the two retainer copies are now the same. One file still
  # needs the user, and eight notes need nothing (VGS-1745).
  printf '%s\n' "Legal/Power of attorney.pdf" >"$cs/unreadable"
  node -e '
const copies = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8"));
for (const c of copies) if (c.Name === "Retainer agreement.docx") { c.Hashes.md5 = "a".repeat(32); c.Size = 1024; }
process.stdout.write(JSON.stringify(copies));' "$cs/copies/Documents/Legal.json" >"$cs/copies/Documents/Legal.json.new" && mv -- "$cs/copies/Documents/Legal.json.new" "$cs/copies/Documents/Legal.json"
  csr run || true
  if tree_has shell/plugins/vgs.google-drive/bin/google-drive '"unreadable-on-drive"'; then
    cs_shots "$m" 8-one-needs needs-you
  else
    cs_shots "$m" 8-one-needs error
  fi
  rm -f -- "$cs/unreadable" "$cs/doubled"
  # The folder pair list cut short, so it is not JSON.
  pairs_file="$home/.config/vgshell/google-drive/pairs.json"
  printf '{"pairs": [{"id": "documents", "label": "Documents", "direction": "pull",' >"$pairs_file"
  csr status || true
  cs_shots "$m" 9-pairs-invalid error pairs-invalid
  csr pairs-reset || fail "googledrive scene: pairs-reset"
  rm -f -- "$cs/secrets/client-id" "$cs/secrets/client-secret" "$cs/secrets/token"
  for a in pull-client-id pull-client-secret pull-token upload-client-id upload-client-secret upload-token; do printf 'old\n' >"$cs/secrets/$a"; done
  printf '{"pairs":[{"id":"documents","label":"Documents","direction":"pull","remote":"Documents","local":"%s"}]}\n' "$home/googledrive-$m/Drive/Documents" >"$pairs_file"
  csr run || true
  cs_shots "$m" 10-migrated authorization-required credential-absent
  # A home in the layout of the plugin's name before the rename, made from
  # what this runner wrote: a paused pair, the hourly units and the three
  # keyring items move under that name while the plugin is off. Its start
  # moves them back and installs the units under its own name, over a
  # systemctl that reads the old service as stopped. The keys go in as
  # files, not through Connect, so the pair records that waited for them
  # go as well: a record left from 10-migrated would still say the pair
  # is not connected.
  cs_keys
  rm -f -- "${home:?}/.local/state/vgshell/google-drive/pairs"/*/state.json
  csr pause || fail "googledrive scene: pause before the rename"
  csr status || fail "googledrive scene: status before the rename"
  expect "Google Drive is off while its home takes the old layout" ok ipc shell setPluginEnabled vgs.google-drive false
  for d in .config .local/state .local/share; do mv -- "$home/$d/vgshell/google-drive" "$home/$d/vgshell/cloud-sync" || fail "googledrive scene: old layout $d"; done
  for u in service timer; do mv -- "$home/.config/systemd/user/vgs-google-drive.$u" "$home/.config/systemd/user/vgs-cloud-sync.$u" || fail "googledrive scene: old $u"; done
  mv -- "$cs/secrets/client-id" "$cs/secrets/client-secret" "$cs/secrets/token" "$cs/old-secrets/" || fail "googledrive scene: old keyring items"
  mv -- "$shim/systemctl" "$cs/systemctl"
  cat >"$shim/systemctl" <<SH
#!/usr/bin/env bash
if [[ \${2:-} == is-active ]]; then "$cs/systemctl" "\$@"; echo inactive; exit 3; fi
exec "$cs/systemctl" "\$@"
SH
  chmod 755 "$shim/systemctl"
  expect "Google Drive is on again over the old layout" ok ipc shell setPluginEnabled vgs.google-drive true
  expect_poll "Google Drive's start moved the old layout" "0 installed" cs_old_layout
  expect_poll "the pause carries over the rename" true cs_code paused
  cs_shots "$m" 11-renamed paused

  rm -f -- "$pairs_file".damaged-* "$home/.config/systemd/user/vgs-google-drive.service" "$home/.config/systemd/user/vgs-google-drive.timer" "$cs"/secrets/*
  # The service watches status.json; its directory stays so the watch holds.
  rm -rf -- "${home:?}/.local/state/vgshell/google-drive/pairs" "${home:?}/.config/vgshell/google-drive"
  rm -f -- "${home:?}/.local/state/vgshell/google-drive/control.json"
  csr status || true
  expect "Google Drive reads its record again after its images" ok ipc vgs.google-drive invoke refresh ""
  expect "Google Drive's widget is unplaced after its images" ok ipc shell setPluginPlaced vgs.google-drive false
  expect "Google Drive is disabled after its images" ok ipc shell setPluginEnabled vgs.google-drive false
  sentinel_restore "$shim/secret-tool"
  rm -f -- "$shim/rclone"
  automations_stand_ins_restore "$cs/systemd"
}

# Idle covers stay off during page captures. A lock or screensaver would
# cover a long page set; no sleep hook should run from its idle state.
lock_row_quiet() {
  python3 - "$home/.config/vgshell/shell.json" "$repo" <<'PY' || fail "writing the quiet idle rows failed"
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
for id, values in (("vgs.lock", {"lockBeforeSleep": False, "idleLockSeconds": 0}), ("vgs.screensaver", {"idleEnabled": False})):
    if not os.path.isfile(os.path.join(sys.argv[2], "shell/plugins", id, "manifest.json")): continue
    row = next((r for r in rows if r.get("id") == id), None)
    if row is None:
        row = {"id": id}
        rows.append(row)
    row.update(values)
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
}

# Release the probe through its fixture owner. The product judge decides
# which requested provider conflicts with the fixture's capabilities.
capture_probe_release() {
  local conflicts
  [[ ${#enable_ids[@]} -gt 0 && -f $home/.config/vgshell/plugins/acme.probe/manifest.json ]] || return 0
  conflicts="$("$node_bin" - "$checkout" "$repo" "$home/.config/vgshell/plugins/acme.probe/manifest.json" "${enable_ids[@]}" <<'JS'
const fs = require("node:fs");
const path = require("node:path");
const [checkout, tree, fixture, ...ids] = process.argv.slice(2);
const { load } = require(path.join(checkout, "bin/lib/qml-library.js"));
const logic = load(path.join(tree, "shell/Core/PluginLogic.js"));
const probe = JSON.parse(fs.readFileSync(fixture, "utf8"));
const held = Object.fromEntries(probe.capabilities.map(name => [name, probe.id]));
console.log(ids.filter(id => logic.lendRefusal(held, JSON.parse(fs.readFileSync(path.join(tree, "shell/plugins", id, "manifest.json"), "utf8"))) !== "").join(","));
JS
  )" || { fail "the requested providers' fixture conflicts are unreadable"; return 1; }
  [[ -n $conflicts ]] || return 0
  expect "the probe releases its capabilities for $conflicts" ok ipc shell setPluginEnabled acme.probe false
  expect_poll "the probe's exclusive providers are gone" False record_exists acme.probe
}

# Apply requested states after every scene fixture has been installed.
# On-demand window and pane hosts own their own first build in the scene.
capture_plugin_states() { # MODE
  local id active_bar live
  active_bar="$(ipc shell listShellConfig | py_reply 'import json,sys; print(json.load(sys.stdin)["bar"]["id"])')" || { fail "the active bar is unreadable"; return 1; }
  for id in "${disable_ids[@]}"; do
    if [[ $id == "$active_bar" ]]; then
      printf 'sandbox-shots: state mode=%s id=%s requested=off reason=active-bar\n' "$1" "$id"
      continue
    fi
    expect "disabling $id for the run is allowed" ok ipc shell setPluginEnabled "$id" false
    expect_poll "$id publishes off for the run" False plugin_enabled "$id"
    expect_poll "$id has no instance for the off run" False record_exists "$id"
  done
  capture_probe_release || return 1
  for id in "${enable_ids[@]}"; do
    if [[ $id == vgs.local-sync ]]; then local_sync_stand_ins "$sandbox/local-sync-enabled" || fail "the Local Sync stand-ins for the run could not be written"; fi
    expect "enabling $id for the run is allowed" ok ipc shell setPluginEnabled "$id" true
    expect_poll "$id publishes on for the run" True plugin_enabled "$id"
    live="$(python3 -c 'import json,sys; kinds=json.load(open(sys.argv[1]))["kinds"]; print(any(k in kinds for k in ("service","bar","background")))' "$repo/shell/plugins/$id/manifest.json")" || { fail "the $id host kinds are unreadable"; return 1; }
    [[ $live != True ]] || expect_poll "$id is built for its live host" True record_exists "$id"
  done
  close_notices
}

# The published inventory supplies actual state for every plugin, including
# required active surfaces not present in a requested state list.
capture_state_record() { # SCENE MODE
  local state theme
  theme="$(ipc smoke themeName)" || { fail "the capture theme is unreadable"; return 1; }
  capture_theme_check "$2" "$theme" || return 1
  state="$(ipc shell listPlugins | py_reply 'import json,sys
rows=json.load(sys.stdin).get("plugins")
enabled,disabled=(set(a.split()) for a in sys.argv[1:])
def state(r):
    value={k:r[k] for k in ("id","enabled","kinds","requirements")}
    value["requested"]="on" if r["id"] in enabled else "off" if r["id"] in disabled else "unchanged"
    value["reason"]="active-bar" if value["requested"]=="off" and r["enabled"] and "bar" in r["kinds"] else ""
    return value
print("absent" if not isinstance(rows,list) or not rows else json.dumps([state(r) for r in rows],sort_keys=True,separators=(",",":")))' "${enable_ids[*]}" "${disable_ids[*]}")" || { fail "the capture plugin state is unreadable"; return 1; }
  [[ $state == \[* ]] || { fail "the capture plugin state is $state"; return 1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$capture_source" "$theme" "${enable_ids[*]}" "${disable_ids[*]}" "$state" >>"$SHOT_DIR/plugin-states.tsv"
}
for scene in "${scenes[@]}"; do
  case $scene in
    bar) need_setup launcher; need_setup panels; need_setup bar ;;
    theme-previews) need_setup launcher; need_setup panels; need_setup bar; need_setup ai-usage ;;
    tooltips) need_setup launcher; need_setup panels; need_setup bar; need_setup tooltips ;;
    jarvis-causes|jarvis-home-repair|jarvis-shell-tools) need_setup bar; need_setup settings; need_setup "$scene" ;;
    ai-usage-states|ai-usage-hide) need_setup ai-usage ;;
    focus) need_setup settings ;;
    info-dialog) need_setup info-dialog ;;
    focus-open) need_setup focus-open ;;
    flyout-titles) need_setup panels ;;
    narrow) for s in launcher panels bar devtools dialog notifications gallery; do need_setup "$s"; done
      ! scene_ships lock || need_setup lock ;;
    *) need_setup "$scene" ;;
  esac
done
# The title of vsys's one summary warning in the warden's panel, in vsys's
# wording since VSY-279.
shots_vsys_title='1 group is near the memory threshold'
for scene in "${setups[@]}"; do
  case $scene in
    notice-banners)
      # Plant refused results in the disposable product tree. The real
      # callers, their containers and their routing remain the renderer.
      python3 - "$repo" <<'PYBANNERS'
from pathlib import Path
import sys
root = Path(sys.argv[1])
def edit(name, old, new):
    path = root / name
    assert not path.is_symlink()
    source = path.read_text()
    assert source.count(old) == 1, (name, old, source.count(old))
    path.write_text(source.replace(old, new))
def method(plugin, entry, code):
    edit(f"shell/plugins/{plugin}/{entry}.qml", "    id: root\n", "    id: root\n" + code + "\n")
method("vgs.settings", "Window", '''
    property var bannerShotHeads: []
    property string bannerShotText: ""
    function bannerShot(state) {
        bannerShotHeads = [];
        if (state === "list") { showList(Qt.OtherFocusReason); notice = "No plugin named Calendar is available."; }
        else {
            openPlugin("vgs.launcher", Qt.OtherFocusReason, "Settings");
            if (state === "problems") {
                detail.row = Object.assign({}, detail.row, { errors: ["hyprland: SUPER+COMMA for vgs.launcher:toggle skipped: already bound by vgs.settings"] });
                bannerShotText = Reply.line(detail.row.errors[0], plugins, ShortcutLabels.shortcutText);
            }
            if (state === "refusals") bannerShotHeads = ["Could not save this change. Try again.", "Could not open the tool install notice.", "Could not retry the setup step."];
        }
        return state;
    }''')
edit("shell/plugins/vgs.settings/Window.qml", "    function headReplies(id) {", "    function headReplies(id) {\n        if (bannerShotHeads.length) return bannerShotHeads;")
for plugin in ("vgs.packages", "vgs.system"):
    method(plugin, "Pane" if plugin == "vgs.packages" else "Window", '    function bannerShot(state) { ' + ('problem' if plugin == "vgs.packages" else 'notice') + ' = state; return state; }')
for plugin in ("vgs.network", "vgs.tailscale"):
    method(plugin, "Pane", '    function bannerShot(state) { body.localProblem = state; return state; }')
method("vgs.bluetooth", "Panel", '    function bannerShot(state) { power.shell = null; power.problem = state; return state; }')
method("vgs.tailscale", "Panel", '''
    function bannerShot(state) {
        if (state === "exit") { choosing = true; chooser.problem = "This exit node is offline."; }
        else { choosing = false; body.localProblem = "Could not connect. Try again."; }
        return state;
    }''')
method("vgs.vpn", "Pane", '    function bannerShot(state) { return body.bannerShot(state); }')
method("vgs.vpn", "VpnBody", '''
    function bannerShot(state) {
        localProblem = state === "problem" ? "Could not connect. Try again." : "";
        nordSection.bannerShotProblem = state === "problem" ? "" : "Could not load NordVPN locations. Try again.";
        nordSection.opened = state === "nord-dialog";
        if (nordSection.opened) Qt.callLater(nordSection.revealPicker);
        return state;
    }''')
edit("shell/plugins/vgs.vpn/VpnBody.qml", '            visible: root.expanded && root.listed\n            shell: root.shell\n            requestProblem:', '            visible: root.expanded\n            shell: root.shell\n            requestProblem:')
edit("shell/plugins/vgs.vpn/NordSection.qml", '    readonly property string problem: opened && requestProblem !== "" ? requestProblem : state.problem || ""', '    property string bannerShotProblem: ""\n    readonly property string problem: bannerShotProblem || (opened && requestProblem !== "" ? requestProblem : state.problem || "")')
method("vgs.updates", "Window", '''
    property var bannerShotOutcome: null
    function bannerShot(state) { bannerShotOutcome = { ended: state, text: state === "stopped" ? "The update run was stopped." : "The update run failed. Open the last log for details." }; return state; }''')
edit("shell/plugins/vgs.updates/Window.qml", "readonly property var outcome: values.lastRun ?? null", "readonly property var outcome: bannerShotOutcome ?? values.lastRun ?? null")
edit("shell/plugins/vgs.updates/Window.qml", "        refresh();", "")
edit("shell/plugins/vgs.windows/Pane.qml", '    readonly property string layerGlassProblem: layerGlass === null ? "" : layerGlass.operation.reason !== ""\n        ? layerGlass.operation.reason : ["eligible", "not-loaded", "checking"].indexOf(layerGlass.observed.kind) === -1\n            ? layerGlass.observed.reason : ""', '    readonly property string layerGlassProblem: "VGlass could not load. Try rebuilding it."')
PYBANNERS
      tree_rescan "the notice banner capture states are scanned"
      for id in vgs.settings vgs.system; do expect "the banner capture enables $id" ok ipc shell setPluginEnabled "$id" true; done
      close_notices ;;
    updates-flyout)
      # Keep refresh admission and every external package tool out of this
      # visual fixture; the service still owns the published status provider.
      python3 - "$repo/shell/plugins/vgs.updates/Window.qml" <<'PYOPEN'
from pathlib import Path
import sys
p = Path(sys.argv[1]); assert not p.is_symlink()
s = p.read_text(); old = "        refresh();"
assert s.count(old) == 1
p.write_text(s.replace(old, ""))
PYOPEN
      # Each requirement command the shell does not find is stood in, as
      # scene_updates does, so the window is the one a machine with its
      # tools draws. No step runs one: the window's refresh is removed
      # above and the service reads the planted snapshot.
      commands="$(python3 -c 'import json,sys; print("\n".join(r["command"] for r in json.load(open(sys.argv[1]))["requirements"] if "command" in r))' "$repo/shell/plugins/vgs.updates/manifest.json")" ||
        fail "the Updates requirements are unreadable"
      while IFS= read -r command; do
        [[ -n $command && $(shell_resolves "$command") == none ]] || continue
        printf '#!/bin/sh\nexit 99\n' >"$shim/$command" && chmod 755 "$shim/$command" || fail "the $command stand-in is not written"
      done <<<"$commands"
      updates_snapshot_plant
      tree_rescan "the Updates flyout capture fixture is scanned"
      expect "Updates enables for its flyout pictures" ok ipc shell setPluginEnabled vgs.updates true
      expect_poll "Updates reads its flyout cache" 6 updates_pending
      close_notices ;;
    gallery|manager|polkit|greeter|theme-browser|wallpaper-browser|setup-tab|capture-notifications) ;;
    # This scene summons the default-enabled Settings window directly. It
    # needs neither the Settings bar widget nor the Settings scene's fakes.
    jarvis-role) expect_poll "Settings is enabled for the Jarvis role scenes" True plugin_enabled vgs.settings ;;
    reboot-notice)
      devices_ready reboot-notice-shot || exit 77
      devices_system_tree >/dev/null || exit 1
      mkdir -p -- "$devices_system_root/usr/share/libalpm/hooks"
      : >"$devices_system_root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
      updates_snapshot_plant
      tree_rescan "the planted reboot notice hook is scanned"
      expect "Updates enables for the reboot notice" ok ipc shell setPluginEnabled vgs.updates true
      expect_poll "Updates reports its planted snapshot" 6 updates_pending
      shots_baseline_safety expect_poll "the planted hook needs the reboot notice choice" vgsOnly shots_reboot_action
      close_notices ;;
    info-dialog)
      # Use the existing popup readers and pointer helpers from their row.
      eval "$(sed -n '/^info_link_shown() {/p; /^info_link_click() {/,/^}/p' "$checkout/scripts/smoke/rows/settings.sh")"
      for pair in "${info_entries[@]}"; do
        if [[ $pair == vgs.updates:rebootNotice ]]; then
          devices_ready info-dialog-shot || exit 77
          devices_system_tree >/dev/null || exit 1
          mkdir -p -- "$devices_system_root/usr/share/libalpm/hooks"
          : >"$devices_system_root/usr/share/libalpm/hooks/cachyos-reboot-required.hook"
          updates_snapshot_plant
          tree_rescan "the Info popup's reboot notice hook is scanned"
          expect "Updates enables for its Reboot notice info" ok ipc shell setPluginEnabled vgs.updates true
          expect_poll "Updates reports its planted snapshot" 6 updates_pending
          shots_baseline_safety expect_poll "the Info popup's hook needs a choice" vgsOnly shots_reboot_action
          close_notices
        fi
      done
      if [[ -n $click_pane ]]; then
        expect "System enables for the info dialog link" ok ipc shell setPluginEnabled vgs.system true
      fi ;;
    capture)
      expect "enabling Capture for its image is allowed" ok ipc shell setPluginEnabled vgs.capture true
      expect "Capture is hidden from the baseline image" ok ipc shell setPluginPlaced vgs.capture false
      expect_poll "Capture is built for its image" True record_exists vgs.capture ;;
    bluetooth)
      # The scene runs only once the fakes are up, the device guard reads
      # the shell inside the sandbox and the system steps probe the fakes'
      # system tree: enabling vgs.bluetooth starts those probes.
      bluetooth_tree=""
      if devices_ready bluetooth-shot && bluetooth_tree="$(devices_system_tree)"; then
        bluetooth_shot_ready=true
        expect "a nearby keyboard joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_04" bluez add-device 00:1B:66:AA:BB:04 "Desk Keyboard"
        # A second nearby device, so a row the selection is not on takes
        # the pointer.
        expect "a nearby mouse joins the mock" "$bluez_adapter_path/dev_00_1B_66_AA_BB_05" bluez add-device 00:1B:66:AA:BB:05 "Travel Mouse"
      else
        fail "the Bluetooth shot is skipped: its fakes, the device guard or the fakes' system tree failed: ${bluetooth_tree:-unread}"
      fi ;;
    printers)
      printers_tree=""
      if devices_ready printers-shot && printers_tree="$(devices_system_tree)"; then
        printers_shot_ready=true
        device_reply systemctl 0 "" is-active --quiet cups.service
      else
        fail "the Printers shots are skipped: their fakes, the device guard or the fakes' system tree failed: ${printers_tree:-unread}"
      fi ;;
    clipboard)
      # Copies on the nested instance's own clipboard: wl-copy runs with
      # the nested socket alone and keeps no stream of this run's.
      command -v wl-copy >/dev/null && command -v wl-paste >/dev/null || fail "the clipboard image needs wl-copy and wl-paste"
      nested_input_check wl-copy || exit 1
      clipboard_total() { ipc vgs.clipboard invoke rows '' | py_reply 'import json,sys; print(json.load(sys.stdin)["total"])'; }
      clipboard_copy() { "${shell_env[@]}" wl-copy "$@" >/dev/null 2>&1 </dev/null; }
      solid_png "$sandbox/shots-clipboard.png" 320 200 86 130 150 || fail "drawing the clipboard image's picture failed"
      expect "enabling the clipboard history for its image is allowed" ok ipc shell setPluginEnabled vgs.clipboard true
      expect_poll "the clipboard history is built for its image" True record_exists vgs.clipboard
      expect_poll "the clipboard history's store is ready" '"ready"' ipc smoke readInstance service vgs.clipboard store
      clipboard_before="$(clipboard_total)" || clipboard_before=0
      clipboard_copy "Meeting notes: ship the release on Friday"
      expect_poll "the first copy is recorded" "$((clipboard_before + 1))" clipboard_total
      "${shell_env[@]}" wl-copy --type image/png >/dev/null 2>&1 <"$sandbox/shots-clipboard.png"
      expect_poll "the picture is recorded" "$((clipboard_before + 2))" clipboard_total
      clipboard_copy "https://example.org/docs/getting-started"
      expect_poll "the link is recorded" "$((clipboard_before + 3))" clipboard_total
      clipboard_copy "ssh deploy@staging.example.org"
      expect_poll "the command line is recorded" "$((clipboard_before + 4))" clipboard_total
      clipboard_copy "$(printf 'function greet(name) {\n    return "Hello, " + name + "!";\n}\n\nconsole.log(greet("world"));')"
      expect_poll "the code is recorded" "$((clipboard_before + 5))" clipboard_total
      clipboard_pin="$(ipc vgs.clipboard invoke rows 'Meeting notes' | py_reply 'import json,sys; print(json.load(sys.stdin)["rows"][0]["id"])')" || fail "the entry to pin is unreadable"
      expect "the first copy is pinned" ok ipc vgs.clipboard invoke pin "$clipboard_pin" ;;
    traffic)
      cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$shim/bandwhich"
      cp -- "$checkout/scripts/smoke/fixtures/traffic/Service.qml" "$repo/shell/plugins/vgs.traffic/Service.qml"
      mkdir -p -- "$repo/shell/plugins/vgs.traffic/tui"
      cp -- "$checkout/scripts/smoke/fixtures/traffic/allow.sh" "$repo/shell/plugins/vgs.traffic/tui/allow.sh"
      python3 - "$repo/shell/plugins/vgs.traffic/manifest.json" <<'PY2' || fail "planting Traffic's fixture manifest failed"
import json, sys
path = sys.argv[1]
manifest = json.load(open(path))
if "service" not in manifest["kinds"]: manifest["kinds"].append("service")
manifest["entryPoints"]["service"] = "Service.qml"
if "ipc" not in manifest["capabilities"]: manifest["capabilities"].append("ipc")
manifest["tui"] = {"capture": {"script": "tui/allow.sh", "title": "Allow traffic capture"}, "bandwhich": {"script": "tui/allow.sh", "title": "All network traffic"}}
manifest["status"]["capture"]["action"] = {"label": "Allow", "tui": "capture"}
json.dump(manifest, open(path, "w"))
PY2
      tree_rescan "Traffic's fixture is scanned"
      expect "enabling Traffic for its design is allowed" ok ipc shell setPluginEnabled vgs.traffic true
      expect "Traffic's widget is placed" ok ipc shell setPluginPlaced vgs.traffic true
      expect "enabling Settings for Traffic's design is allowed" ok ipc shell setPluginEnabled vgs.settings true
      expect_poll "Traffic's service is built" True record_exists vgs.traffic ;;
    ai-usage)
      # The usage helper of the sandbox's copy asks the endpoint stand-in,
      # its origin edited as rows/ai-usage.sh edits it, and Codex's sign-in
      # is read through the Codex stand-in; spawn's process group ends with
      # the sandbox. Each account's figures and reset times are the
      # stand-ins' answers relative to the request.
      usage_dir="$sandbox/shots-ai-usage"
      mkdir -p -- "$usage_dir"
      printf 'relative\n' >"$usage_dir/mode"
      spawn "$usage_dir/endpoint.log" "$node_bin" "$checkout/scripts/fixtures/ai-usage/endpoint.js" "$usage_dir/port" "$usage_dir/mode" "$usage_dir/requests"
      usage_port() { if [[ -s $usage_dir/port ]]; then echo ready; else echo waiting; fi; }
      expect_poll "the stand-in usage endpoint listens" ready usage_port
      python3 "$checkout/scripts/smoke/fixtures/ai-usage/edit.py" "$repo/shell/plugins/vgs.ai-usage/backend/usage.js" 'const ORIGIN = "https://api.anthropic.com";' "const ORIGIN = \"http://127.0.0.1:$(cat -- "$usage_dir/port")\";" || fail "pointing the usage helper at the stand-in failed"
      ln -sfn -- "$checkout/scripts/fixtures/ai-usage/codex" "$shim/codex"
      # Published gateway-shaped and Copilot-shaped readings plant API
      # billing and a Copilot card with its details without a keyring or a
      # live Vercel or GitHub request, in this sandbox copy alone.
      python3 "$checkout/scripts/smoke/fixtures/ai-usage/edit.py" "$repo/shell/plugins/vgs.ai-usage/backend/usage.js" '    return { accounts, partial, gatewayKey };' '    accounts.push({ id: "gateway-shots", provider: "gateway", label: "AI Gateway", email: "", state: "ok", windows: [{ name: "credits", usedPercent: 64, resetsAt: null }], credits: null, details: { gateway: { balance: 36, totalUsed: 64 } } });
    accounts.unshift({ id: "copilot-shots", provider: "copilot", email: "octo-user", state: "ok", windows: [{ name: "credits", usedPercent: 82.8, resetsAt: Date.now() + 1101600000 }], credits: { unit: "credits", used: 828000, granted: 1000000, monthUsed: 828000 }, details: { copilotRenewsAt: Date.now() + 1101600000, copilotMonthUsed: 828000 } });
    return { accounts, partial, gatewayKey };' || fail "planting the API gateway and Copilot readings failed"
      usage_shot_want='["no-plan", "ok", "ok", "ok", "ok", "ok"]'
      if [[ " ${scenes[*]} " == *" ai-usage-states "* ]]; then
        # For ai-usage-states, two Claude Code readings ahead of the others:
        # one at its full weekly limit, and one whose first read Claude
        # turned away, so it holds no figures. The ai-usage scene, named
        # beside it, draws them too.
        python3 "$checkout/scripts/smoke/fixtures/ai-usage/edit.py" "$repo/shell/plugins/vgs.ai-usage/backend/usage.js" '    return { accounts, partial, gatewayKey };' '    accounts.unshift({ id: "claude-full", provider: "claude", label: "Claude Code", email: "full@example.invalid", state: "ok", windows: [{ name: "five_hour", usedPercent: 42, resetsAt: Date.now() + 19800000 }, { name: "seven_day", usedPercent: 100, resetsAt: Date.now() + 280800000 }, { name: "seven_day_fable", usedPercent: 12, resetsAt: Date.now() + 280800000 }], credits: null, details: {} },
          { id: "claude-limited", provider: "claude", label: "Claude Code", email: "limited@example.invalid", state: "limited", windows: [], credits: null, details: {} });
    return { accounts, partial, gatewayKey };' || fail "planting the AI Usage states failed"
        usage_shot_want='["limited", "no-plan", "ok", "ok", "ok", "ok", "ok", "ok"]'
      fi
      if [[ " ${scenes[*]} " == *" ai-usage-hide "* ]]; then
        # For ai-usage-hide, a Claude Code folder whose sign-in file holds
        # no sign-in the helper can read, beside a profile naming its
        # email. The ai-usage scene, named beside it, draws it too.
        python3 - "$home" <<'PY' || fail "planting the unreadable Claude Code sign-in failed"
import json, os, sys
folder = os.path.join(sys.argv[1], ".claude-unread")
os.makedirs(folder, exist_ok=True)
json.dump({"claudeAiOauth": "unreadable"}, open(os.path.join(folder, ".credentials.json"), "w"))
json.dump({"oauthAccount": {"emailAddress": "unread@example.invalid"}}, open(os.path.join(folder, ".claude.json"), "w"))
PY
        usage_shot_want="$(python3 -c 'import json,sys; print(json.dumps(sorted(json.loads(sys.argv[1]) + ["failed"])))' "$usage_shot_want")"
      fi
      python3 - "$home" <<'PY' || fail "planting the AI Usage sign-ins failed"
import json, os, sys, time
home = sys.argv[1]
for folder, plan in ((".claude", "max"), (".claude-work", "pro")):
    os.makedirs(os.path.join(home, folder), exist_ok=True)
    token = "sk-ant-oat01-shots-" + folder.strip(".") + "-" + "0" * 16
    json.dump({"claudeAiOauth": {"accessToken": token, "refreshToken": "shots-refresh", "expiresAt": int(time.time() * 1000) + 3600000,
               "scopes": ["user:inference"], "subscriptionType": plan}}, open(os.path.join(home, folder, ".credentials.json"), "w"))
os.makedirs(os.path.join(home, ".codex"), exist_ok=True)
json.dump({"OPENAI_API_KEY": None, "tokens": {"access_token": "shots-access"}}, open(os.path.join(home, ".codex", "auth.json"), "w"))
open(os.path.join(home, ".codex", "stand-in-mode"), "w").write("relative\n")
os.makedirs(os.path.join(home, ".codex-api"), exist_ok=True)
json.dump({"OPENAI_API_KEY": "shots-api-key"}, open(os.path.join(home, ".codex-api", "auth.json"), "w"))
open(os.path.join(home, ".codex-api", "stand-in-mode"), "w").write("api-key\n")
PY
      # The planted AI Gateway reading draws a card only with AI Gateway
      # credits on (UsageView.js shownProvider), which the manifest leaves
      # off, so this copy's default turns them on.
      python3 - "$repo/shell/plugins/vgs.ai-usage/manifest.json" <<'PY' || fail "turning on AI Gateway credits failed"
import json, sys
path = sys.argv[1]
manifest = json.load(open(path))
assert manifest["settings"]["aiGateway"] is False, "the shipped default changed"
manifest["settings"]["aiGateway"] = True
json.dump(manifest, open(path, "w"))
PY
      tree_rescan "the AI Usage stand-ins are scanned"
      expect "enabling AI Usage for its dropdown is allowed" ok ipc shell setPluginEnabled vgs.ai-usage true
      expect "AI Usage's widget is placed" ok ipc shell setPluginPlaced vgs.ai-usage true
      expect_poll "AI Usage's service is built" True record_exists vgs.ai-usage
      usage_shot_states() { ipc smoke readInstance service vgs.ai-usage usage | py_reply 'import json,sys; u=json.load(sys.stdin); print("none" if u is None else json.dumps(sorted(a["state"] for a in u["accounts"])))'; }
      expect_poll "every planted account reads" "$usage_shot_want" usage_shot_states
      expect_poll "AI Usage's widget shows" true ipc smoke readInstance "$(bar_key)" vgs.ai-usage visible ;;
    keyhints)
      for id in vgs.launcher vgs.keyhints; do
        expect "enabling $id for the Key Hints image is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the Key Hints image" True record_exists "$id"
      done ;;
    bar)
      expect "showing the Plugins plug in the bar is allowed" ok ipc shell setPluginPlaced vgs.settings true ;;
    tooltips)
      # Every first-party plugin with a bar widget, enabled and placed; the
      # requirement notices that raises close before any shot.
      local_sync_stand_ins "$sandbox/local-sync-tooltips" || fail "the Local Sync stand-ins for the tooltips could not be written"
      for id in "${tooltip_widgets[@]}"; do
        expect "enabling $id for its tooltip is allowed" ok ipc shell setPluginEnabled "$id" true
        expect "$id is placed for its tooltip" ok ipc shell setPluginPlaced "$id" true
      done
      for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
      for _ in $(seq 1 16); do
        shown="$(notice_plugin)" || shown=unread
        [[ $shown == null ]] && break
        expect_poll "the requirement notice of $shown maps" 1 layer_count vgs:notice
        expect_poll "the requirement notice of $shown holds the keyboard" true ipc smoke noticeFocused
        type_keys -k Escape || fail "sending Escape to the requirement notice of $shown failed"
        expect_poll "Escape closes the requirement notice of $shown" closed notice_moved_from "$shown"
      done
      expect_poll "Escape closed every requirement notice" null notice_shown ;;
    panels)
      # The warden reads a fresh status from its runtime dir, with a vsys
      # whose summary names one warning and a notify-send that sends
      # nothing; the updates service reads the planted snapshot, checked
      # now, so no check runs while it is younger than the interval. The
      # requirement notice Updates raises closes before the desktop sample,
      # which its scrim would cover.
      printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/notify-send"
      cat >"$shim/vsys" <<'SH'
#!/usr/bin/env bash
[[ "$*" == "--once --summary" ]] || exit 0
printf '%s\n' '{"schema": "vsys.summary.v2", "time": 1, "verdict": [{"cause": "memory-high", "level": "warn", "subject": "/agents.slice", "title": "1 group is near the memory threshold", "processes": [{"pid": 4242, "name": "node"}, {"pid": 4243, "name": "bash"}], "open": []}], "meters": [], "errors": []}'
SH
      chmod 755 "$shim/notify-send" "$shim/vsys"
      mkdir -p -- "$warden_dir"
      warden_put calm 0 >/dev/null || fail "writing the warden's calm status failed"
      updates_snapshot_plant
      tree_rescan "the panels' stand-ins are scanned"
      for id in vgs.agent-warden vgs.updates; do
        expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built" True record_exists "$id"
      done
      expect_poll "the updates service reads the planted snapshot" 6 updates_pending
      expect "the updates service runs no check" False updates_checking
      close_notices
      expect "enabling vgs.themes for its panel is allowed" ok ipc shell setPluginEnabled vgs.themes true ;;
    warden-states)
      # The warden reads each status from its runtime dir, with a vsys
      # stand-in whose summary the scene writes, panels' one memory warning
      # until a shot names another (warden_shot_vsys_put); notices go to the
      # sandbox's own notification server, which the scene turns on for its
      # cards.
      warden_shot_vsys_put memory
      cat >"$shim/vsys" <<SH
#!/usr/bin/env bash
[[ "\$*" == "--once --summary" ]] || exit 0
cat -- '$sandbox/vsys-summary.json'
SH
      chmod 755 "$shim/vsys"
      mkdir -p -- "$warden_dir"
      warden_put calm 0 >/dev/null || fail "writing the warden's calm status failed"
      tree_rescan "the warden's stand-ins are scanned"
      expect "enabling vgs.agent-warden is allowed" ok ipc shell setPluginEnabled vgs.agent-warden true
      expect_poll "vgs.agent-warden is built" True record_exists vgs.agent-warden ;;
    devtools)
      devtools_stand_ins
      tree_rescan "the Dev Tools stand-ins are scanned"
      expect "enabling vgs.devtools is allowed" ok ipc shell setPluginEnabled vgs.devtools true
      expect_poll "vgs.devtools is built" True record_exists vgs.devtools ;;
    dialog|by-hand)
      mkdir -p "$home/.config/vgshell/plugins/acme.needs"
      cp -R -- "$fixtures/acme.needs/." "$home/.config/vgshell/plugins/acme.needs/"
      tree_rescan "the needs fixture is scanned"
      expect_poll "the needs fixture is listed" True plugin_known acme.needs ;;
    lock) lock_row_quiet ;;
    page-links)
      # The panel fixture draws one FormRow message holding a page
      # reference to the probe fixture; its handler opens the page only in
      # a tree whose FormRow forwards the reference.
      for fixture in acme.probe acme.surfaces; do
        mkdir -p "$home/.config/vgshell/plugins/$fixture"
        cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
      done
      python3 - "$home/.config/vgshell/plugins/acme.surfaces/Summoned.qml" "$page_links_text" "$page_links_forward" <<'PYEDIT'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
text = path.read_text()
marker = "    Item {\n        id: container\n"
assert text.count(marker) == 1, "the menu anchor container must occur once"
handler = "        onWarningPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)\n" if sys.argv[3] == "true" else ""
row = "    FormRow {\n        id: pageLinkRow\n        width: parent.width\n        labelColumn: false\n        warning: " + repr(sys.argv[2]).replace("'", '"') + "\n        warningTone: \"muted\"\n" + handler + "    }\n"
surface = "    Surface { anchors.fill: parent; z: -1 }\n"
path.write_text(text.replace(marker, surface + row + "    SectionHeader { y: pageLinkRow.height + Theme.stack.section; width: parent.width; text: \"Probe\" }\n" + marker, 1))
PYEDIT
      tree_rescan "the page link fixtures are scanned"
      for id in acme.probe acme.surfaces vgs.settings; do
        expect_poll "$id is listed for the page link" True plugin_known "$id"
        expect "enabling $id for the page link is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the page link" True record_exists "$id"
      done ;;
    tooltip-link)
      # The fixture where the tree ships it; else a widget with the same
      # item and tooltip, which an older tree draws as it drew every line.
      mkdir -p "$home/.config/vgshell/plugins/acme.tiplink"
      if [[ -f $fixtures/acme.tiplink/Widget.qml ]]; then
        cp -R -- "$fixtures/acme.tiplink/." "$home/.config/vgshell/plugins/acme.tiplink/"
      else
        cat >"$home/.config/vgshell/plugins/acme.tiplink/manifest.json" <<'TIPLINK'
{ "schemaVersion": 1, "id": "acme.tiplink", "name": "Tip link", "version": "0.1.0", "author": "acme", "description": "a bar tooltip that names another plugin's page",
  "kinds": ["bar-widget"], "entryPoints": { "bar-widget": "Widget.qml" }, "defaultSection": "right" }
TIPLINK
        cat >"$home/.config/vgshell/plugins/acme.tiplink/Widget.qml" <<'TIPLINK'
import QtQuick
import qs.Ui
BarWidget {
    implicitWidth: item.implicitWidth
    implicitHeight: barSize
    BarItem {
        id: item
        anchors.verticalCenter: parent.verticalCenter
        iconName: "flask-conical"
        label: "Tip link"
        tooltip: "Idle is not set up"
        tooltipDetails: ["Finish on its [Details](page:acme.idle/Details)."]
    }
}
TIPLINK
      fi
      tree_rescan "the tooltip link widget is scanned"
      expect_poll "the tooltip link widget is listed" True plugin_known acme.tiplink
      expect_poll "the tooltip link widget is built in the bar" True record_exists acme.tiplink ;;
    plugin-messages)
      # The clipboard's store needs the nested clipboard's tools, as the
      # clipboard scene does.
      command -v wl-copy >/dev/null && command -v wl-paste >/dev/null || fail "the plugin messages need wl-copy and wl-paste"
      lock_row_quiet
      for id in vgs.notifications vgs.clipboard; do
        expect "enabling $id for the plugin messages is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the plugin messages" True record_exists "$id"
      done ;;
    launcher|notifications)
      # The notifications read the synthetic Slack's workspace list once,
      # when they start, beside a stub libsecret that holds no token: the
      # photo helper refuses any other secret-tool in the sandbox, and with
      # the stub it builds the custom emoji from the synthetic cache alone.
      if [[ $scene == notifications ]]; then
        mkdir -p -- "$home/.config/Slack"
        cp -R -- "$checkout/scripts/smoke/fixtures/slack/." "$home/.config/Slack/"
        printf '#!/usr/bin/env bash\nexit 1\n' >"$shim/secret-tool"
        chmod 755 "$shim/secret-tool"
        expect "enabling vgs.themes for the notification backgrounds is allowed" ok ipc shell setPluginEnabled vgs.themes true
      fi
      expect "enabling vgs.$scene is allowed" ok ipc shell setPluginEnabled "vgs.$scene" true
      expect_poll "vgs.$scene is built" True record_exists "vgs.$scene" ;;
    focus-open)
      mkdir -p "$home/.config/vgshell/plugins/acme.probe"
      cp -R -- "$fixtures/acme.probe/." "$home/.config/vgshell/plugins/acme.probe/"
      tree_rescan "the comparison fixture is scanned"
      expect_poll "the comparison fixture is listed" True plugin_known acme.probe
      for id in acme.probe vgs.settings; do
        expect "enabling $id for the comparison is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built for the comparison" True record_exists "$id"
      done ;;
    settings|plugin-pages)
      lock_row_quiet
      # The Settings window lists the probe fixture, a plugin with many
      # grouped settings, and the launcher, a plugin with a key; both
      # enabled, so their pages are editable. Three more fixtures make the
      # plugin list longer than the title menu's nine rows, so the menu
      # scrolls.
      for fixture in acme.probe acme.bare acme.idle acme.locker; do
        mkdir -p "$home/.config/vgshell/plugins/$fixture"
        cp -R -- "$fixtures/$fixture/." "$home/.config/vgshell/plugins/$fixture/"
      done
      # The notifications' page reads the synthetic Slack's workspace list
      # and a stub libsecret, whose `<account> <state>` lines answer the
      # token probe's search as libsecret's secret-tool does: acme's own
      # token stored, globex's absent. A
      # lookup finds no token, so the photo helper calls nothing.
      mkdir -p -- "$home/.config/Slack"
      cp -R -- "$checkout/scripts/smoke/fixtures/slack/." "$home/.config/Slack/"
      printf '%s\n' "slack:T0ACME present" "slack:T0GLOBEX absent" >"$shim/secret-tool.states"
      cat >"$shim/secret-tool" <<SH
#!/usr/bin/env bash
[[ \${1:-} == search && \${2:-} == service && \${3:-} == vgs-notifications && \${4:-} == account && \$# -eq 5 ]] || exit 1
account="\$5" state=absent
while read -r name answer; do [[ \$name == "\$account" ]] && state="\$answer"; done <"$shim/secret-tool.states"
case "\$state" in
  present) printf '[/1]\\nlabel = VGS notifications Slack token\\n'; printf 'attribute.service = vgs-notifications\\nattribute.account = %s\\n' "\$account" >&2 ;;
  locked) printf '[/1]\\nlabel = VGS notifications Slack token\\n'; printf 'secret-tool: Cannot get secret of a locked object\\nattribute.service = vgs-notifications\\nattribute.account = %s\\n' "\$account" >&2 ;;
esac
SH
      chmod 755 "$shim/secret-tool"
      # The Slack token rows belong to the owner-only Slack photos extra
      # (docs/decisions/D075-consumer-features-need-no-developer-setup.md),
      # off by default: the plugins row turns it on, so the page shows the
      # rows. A tree from before the extra passes the key on unread.
      python3 - "$home/.config/vgshell/shell.json" <<'PY'
import json, os, sys
path = sys.argv[1]
config = json.load(open(path))
rows = config.setdefault("plugins", [])
row = next((r for r in rows if r.get("id") == "vgs.notifications"), None)
if row is None:
    row = {"id": "vgs.notifications"}
    rows.append(row)
row["slackPhotos"] = True
with open(path + ".tmp", "w") as out:
    json.dump(config, out)
os.replace(path + ".tmp", path)
PY
      tree_rescan "the fixtures are scanned"
      expect_poll "the probe fixture is listed" True plugin_known acme.probe
      for id in acme.probe vgs.launcher vgs.notifications vgs.settings; do
        expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
        expect_poll "$id is built" True record_exists "$id"
      done
      if "$has_setup_steps"; then
        # The setup steps' pages: the status fixture, Automations over
        # the harness's loginctl sentinel, which answers lingering off, and
        # a systemctl stand-in that reaches no systemd, and Themes with the
        # chromium target shipped, so a host with a Chromium-family browser
        # and no writer offers its install.
        mkdir -p "$home/.config/vgshell/plugins/acme.status"
        cp -R -- "$fixtures/acme.status/." "$home/.config/vgshell/plugins/acme.status/"
        [[ -f $sandbox/shots-device-systemctl ]] || cp -- "$shim/systemctl" "$sandbox/shots-device-systemctl"
        printf '#!/usr/bin/env bash\nexit 0\n' >"$shim/systemctl"
        chmod 755 "$shim/systemctl"
        cp -R -- "$fixture_targets/chromium" "$repo/themes/targets/chromium"
        tree_rescan "the status fixture is scanned"
        expect_poll "the status fixture is listed" True plugin_known acme.status
        for id in acme.status vgs.automations vgs.agent-warden vgs.devtools; do
          expect "enabling $id is allowed" ok ipc shell setPluginEnabled "$id" true
          expect_poll "$id is built" True record_exists "$id"
        done
        # Agent Warden and Dev Tools require vsys and mise, which the shell
        # finds absent, so enabling them raises the core's requirement
        # notice for each; every one closes before any shot.
        for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
        close_notices
        expect "the themes plugin is disabled to read the shipped target" ok ipc shell setPluginEnabled vgs.themes false
        expect_poll "the themes service is gone" False record_exists vgs.themes
        expect "the themes plugin is enabled with the target shipped" ok ipc shell setPluginEnabled vgs.themes true
        expect_poll "the themes service is built" True record_exists vgs.themes
      fi ;;
  esac
done

sysmon_shot_placed() { ipc shell listShellConfig | py_reply 'import json,sys; l=json.load(sys.stdin)["bar"]["layout"]; print(" ".join(e["id"] for s in ("left","center","right") for e in l.get(s,[])))'; }
# The bar holds System Monitor alone, placed by the shell's own placement
# write: a bar.layout entry holds an id and no setting
# (ConfigLogic.configError). A disabled plugin's entry draws nothing and its
# removal is refused, so it stays.
sysmon_shot_layout() {
  local placed id reply
  placed="$(sysmon_shot_placed)" || { fail "the bar layout is unreadable"; return; }
  [[ $placed != vgs.sysmon ]] || return 0
  for id in $placed; do
    [[ $id != vgs.sysmon ]] || continue
    reply="$(ipc shell setPluginPlaced "$id" false)" || reply="unanswered"
    [[ $reply == ok || $reply == "refused: placed=$id reason=disabled" ]] || fail "the bar gives up $id for the sysmon shots: got $reply"
  done
  expect "System Monitor is placed" ok ipc shell setPluginPlaced vgs.sysmon true
  expect "System Monitor sits at the right" ok ipc shell movePluginWidget vgs.sysmon right 0
  expect_poll "the sysmon layout settles" true ipc smoke configSettled
  # Every write answers with the judge's verdict on the user file as the
  # shell last read it: a refused layout answers user-config=malformed here.
  expect "the judge accepts the written bar layout" ok ipc shell setPluginEnabled vgs.sysmon true
}
# Each setting goes into the plugin's row through the Settings window's own
# write, the one its fields call.
sysmon_shot_settings() { # MASK CPU_TEMP GPU_TEMP UNIT SWAP
  local expected key value
  sysmon_shot_layout
  expect "Settings opens for the sysmon settings" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  while read -r key value; do
    expect "Settings writes System Monitor's $key" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting "{\"id\":\"vgs.sysmon\",\"key\":\"$key\",\"value\":$value}"
  done < <(python3 -c 'import json,sys;m=int(sys.argv[1])
for k,v in [("showCpu",bool(m&1)),("showMemory",bool(m&2)),("showGpu",bool(m&4)),("cpuTemperature",sys.argv[2]=="true"),("gpuTemperature",sys.argv[3]=="true"),("memoryUnit",sys.argv[4]),("showSwap",sys.argv[5]=="true")]: print(k,json.dumps(v))' "$@")
  settings_close
  expect_poll "the sysmon configuration settles" true ipc smoke configSettled
  expected="$(python3 -c 'import json,sys;m=int(sys.argv[1]);print(json.dumps([bool(m&1),bool(m&2),bool(m&4),sys.argv[2]=="true",sys.argv[3]=="true",sys.argv[4],sys.argv[5]=="true"]))' "$@")" || { fail "the sysmon shot settings are unreadable"; return; }
  expect_poll "the sysmon widget has current toggles" "$expected" sysmon_shot_toggles
  expect "the fixture holds the widget status" held ipc smoke holdStatus "$(bar_key)" vgs.sysmon
}
sysmon_shot_toggles() { ipc smoke readInstance "$(bar_key)" vgs.sysmon settings | py_reply 'import json,sys; s=json.load(sys.stdin);print(json.dumps([s.get("showCpu"),s.get("showMemory"),s.get("showGpu"),s.get("cpuTemperature"),s.get("gpuTemperature"),s.get("memoryUnit"),s.get("showSwap")]))'; }
sysmon_shot_fixture() {
  local readings
  readings="$(cat -- "$checkout/scripts/smoke/fixtures/sysmon/$1.json")" || { fail "the $1 fixture is unreadable"; return; }
  expect "the $1 readings publish" ok ipc smoke heldStatusSet readings "$readings"
}
scene_sysmon() {
  local mode="$1" mask name
  tree_rescan "the btop fixture is scanned"
  expect "System Monitor is enabled" ok ipc shell setPluginEnabled vgs.sysmon true
  for mask in 1 2 4 3 5 6 7 0; do
    sysmon_shot_settings "$mask" false false percent false
    sysmon_shot_fixture normal
    name="$(python3 -c 'import sys;m=int(sys.argv[1]);print("-".join(n for b,n in [(1,"cpu"),(2,"memory"),(4,"gpu")] if m&b) or "none")' "$mask")" || { fail "the sysmon reading combination is unreadable"; return; }
    park_pointer
    take "sysmon-$mode-combination-$name"
  done
  sysmon_shot_settings 7 true true percent false
  sysmon_shot_fixture normal
  take "sysmon-$mode-both-temperatures"
  sysmon_shot_settings 7 true false percent false
  take "sysmon-$mode-cpu-temperature"
  sysmon_shot_settings 7 false true percent false
  take "sysmon-$mode-gpu-temperature"
  sysmon_shot_settings 7 true true used true
  take "sysmon-$mode-used-gb-swap"
  sysmon_shot_settings 7 true true percent false
  for name in zero warning danger unknown no-gpu asleep; do
    sysmon_shot_fixture "$name"
    take "sysmon-$mode-$name"
    if [[ $name == asleep || $name == no-gpu || $name == unknown ]]; then
      expect "the widget opens its anchored flyout" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
      expect_poll "the System Monitor flyout is built" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
      take "sysmon-$mode-flyout-$name"
      expect "the flyout closes" ok ipc shell hide panel vgs.sysmon
    fi
  done
  sysmon_shot_fixture normal
  expect "the widget opens its detail flyout" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
  expect_poll "the System Monitor flyout is built" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
  take "sysmon-$mode-flyout-see-all"
  expect "the flyout closes" ok ipc shell hide panel vgs.sysmon
}

# tui-edges: System Monitor's See all opens the host's btop in the host's
# Ghostty through the real xdg-terminal-exec, first with btop's theme
# target alone shipped and then with Ghostty's beside it, each after one
# `theme apply vgs`. Ghostty pads its grid and keeps the remainder of a
# cell (shell/Core/HyprlandLayer.js, TUI_PADDING) in its own background, so
# the band between the window's edge and btop matches btop only when the
# terminal carries the applied theme. The first window measures that band
# on each side as the lines of the corner's colour, which must differ from
# btop's background there; the second must hold only btop's background in
# the same lines. The launcher runs nothing but System Monitor's btop
# script, byte for byte the sandbox's copy, which execs btop. A last window
# under the catalog's flexoki-light is the light panel. btop draws memory as
# meters (mem_graphs), whose cells up to half the meter hold the gradient's
# start, so the second window's Free meter and the light window's Used
# meter are read as exact colours, as are the light window's process box
# figures, each in a colour of btop's process gradient, and its CPU box
# figures, each in a colour of its CPU or temperature gradient.
tui_edges_windows() { hypr -j clients | py_reply 'import json,sys; print(len([c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui.wide" and c["mapped"]]))'; }
tui_edges_box() { hypr -j clients | py_reply 'import json,sys; c=[c for c in json.load(sys.stdin) if c["class"] == "org.vgs.tui.wide" and c["mapped"]]; print("%s %d %d %d %d" % (c[0]["address"], c[0]["at"][0], c[0]["at"][1], c[0]["size"][0], c[0]["size"][1]) if len(c) == 1 else "none")'; }
# tui_edges_running COMM: `running` while a process in the fence's PID
# namespace, whose /proc lists no other, is COMM.
tui_edges_running() {
  python3 -c 'import os,sys
names = set()
for p in os.listdir("/proc"):
    if p.isdigit():
        try: names.add(open("/proc/%s/comm" % p).read().strip())
        except OSError: pass
print("running" if sys.argv[1] in names else "absent")' "$1"
}
# tui_edges_file PATH [LINE]: `present` when PATH exists and, given LINE,
# holds it as a whole line; else `absent`.
tui_edges_file() { if [[ -f $1 ]] && { [[ $# -lt 2 ]] || grep -qxF -- "$2" "$1"; }; then echo present; else echo absent; fi; }
# tui_edges_read KIND [ARG...]: one capture of the TUI window at scale 1.
# `drawn BG` once a quarter of the window's middle is BG, which only btop
# paints (theme_background); `band` the depth in pixels of each side's
# lines that hold nothing but the window corner's colour, then that
# colour, as `L R T B RRGGBB`; `sides BG L R T B` the sides whose outer L,
# R, T or B lines hold a pixel other than BG, or `none`; `meter RRGGBB`
# `held` once 16 pixels of the window's lower left, left of two fifths and
# below half, where btop draws memory, disks and network and neither its
# CPU nor its process box, are RRGGBB; `names BG FAINT START MID END` the
# colour of btop's process gradient, drawn on 4 or more pixels of the
# window's lower right quarter, inside its process box, whose contrast on BG
# is lowest, as `lowest=RRGGBB ratio=R.RR`, or `none`. The gradient is
# btop's own: program names, MemB and Cpu% figures take START, MID and END
# by their own share, faded toward FAINT (inactive_fg) in the rows below
# the first. `cpu BG CSTART CMID CEND TSTART TMID TEND` the same reading
# of btop's CPU (cpu_*) and temperature (temp_*) gradients in the window's
# right half above three tenths of its height, inside its CPU box, where
# btop draws the per-core percentages and temperatures.
tui_edges_read() { # drawn BG | band | sides BG L R T B | meter RRGGBB | names BG FAINT START MID END | cpu BG CSTART CMID CEND TSTART TMID TEND
  local box address x y w h
  box="$(tui_edges_box)" || return
  [[ $box != none ]] || { echo no-window; return; }
  read -r address x y w h <<<"$box"
  # A PPM is binary, which py_reply's text capture would cut at a NUL byte.
  shot_grim "$SHOT_SOCKET" "$SHOT_RUNTIME_DIR" -s 1 -g "$x,$y ${w}x$h" -t ppm - 2>/dev/null | python3 -c '
import sys
data = sys.stdin.buffer.read()
head = data.split(b"\n", 3)
if len(head) != 4 or head[0] != b"P6":
    print("unreadable"); sys.exit(1)
w, h = map(int, head[1].split())
px = head[3]
if len(px) < w * h * 3:
    print("partial"); sys.exit(1)
at = lambda x, y: px[3 * (y * w + x):3 * (y * w + x) + 3]
row = lambda y: {at(x, y) for x in range(w)}
col = lambda x: {at(x, y) for y in range(h)}
kind = sys.argv[1]
if kind == "drawn":
    want = bytes.fromhex(sys.argv[2])
    middle = [at(x, y) for y in range(h // 5, h * 4 // 5) for x in range(w // 5, w * 4 // 5)]
    same = sum(1 for p in middle if p == want)
    print("drawn" if middle and same * 4 >= len(middle) else "share=%.3f" % (same / len(middle) if middle else 0))
elif kind == "band":
    corner = at(0, 0)
    def depth(lines):
        n = 0
        for line in lines:
            if line != {corner}: break
            n += 1
        return n
    print(depth(col(x) for x in range(w)), depth(col(x) for x in range(w - 1, -1, -1)),
          depth(row(y) for y in range(h)), depth(row(y) for y in range(h - 1, -1, -1)), corner.hex())
elif kind == "meter":
    want = bytes.fromhex(sys.argv[2])
    same = sum(1 for y in range(h // 2, h) for x in range(w * 2 // 5) if at(x, y) == want)
    print("held" if same >= 16 else "pixels=%d" % same)
elif kind in ("names", "cpu"):
    bg, *stops = (bytes.fromhex(c) for c in sys.argv[2:])
    # btop_theme.cpp generateGradients, its integer division truncating.
    def gradient(a, m, b):
        stops, span = ([a, m, b], 50) if m else ([a, b], 100)
        out = []
        for i in range(101):
            s = 0 if i <= span else 1
            lo, hi, n = stops[s], stops[s + 1], i - span * s
            out.append(bytes(lo[c] + int(n * (hi[c] - lo[c]) / span) for c in range(3)))
        return out
    if kind == "names":
        faint, start, mid, end = stops
        colours, rows = set(gradient(start, mid, end)) | set(gradient(faint, None, start)), range(h // 2, h)
    else:
        colours, rows = set(gradient(*stops[:3])) | set(gradient(*stops[3:])), range(h * 3 // 10)
    count = {}
    for y in rows:
        for x in range(w // 2, w):
            p = at(x, y)
            if p in colours: count[p] = count.get(p, 0) + 1
    def lum(p):
        v = [c / 255 for c in p]
        v = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in v]
        return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
    ratio = lambda p: (max(lum(p), lum(bg)) + 0.05) / (min(lum(p), lum(bg)) + 0.05)
    drawn = [p for p, n in count.items() if n >= 4]
    low = min(drawn, key=ratio, default=None)
    print("none" if low is None else "lowest=%s ratio=%.2f" % (low.hex(), int(ratio(low) * 100) / 100))
else:
    want = bytes.fromhex(sys.argv[2])
    l, r, t, b = map(int, sys.argv[3:7])
    lines = {"left": [col(x) for x in range(l)], "right": [col(w - 1 - x) for x in range(r)],
             "top": [row(y) for y in range(t)], "bottom": [row(h - 1 - y) for y in range(b)]}
    print(",".join(side for side, ls in lines.items() if any(s != {want} for s in ls)) or "none")
' "$@"
}
# tui_edges_band_other BG L R T B RRGGBB: `band` when each depth is above
# zero and the band's colour is not BG.
tui_edges_band_other() {
  [[ $# -eq 6 && $2 =~ ^[1-9][0-9]*$ && $3 =~ ^[1-9][0-9]*$ && $4 =~ ^[1-9][0-9]*$ && $5 =~ ^[1-9][0-9]*$ && $6 != "$1" ]] && echo band || echo "no-band:${*:2}"
}
tui_edges_refused() { if [[ -s $sandbox/tui-edges.refused ]]; then tr '\n' ';' <"$sandbox/tui-edges.refused"; echo; else echo none; fi; }
# tui_edges_slot NAME SLOT: package NAME's terminal colour SLOT, as rrggbb.
tui_edges_slot() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["slots"][sys.argv[2]].lstrip("#").lower())' "$repo/themes/$1/terminal.json" "$2"; }
# tui_edges_key FILE KEY: btop theme FILE's colour KEY, as rrggbb.
tui_edges_key() { sed -n "s/^theme\[$2\]=\"#\([0-9a-fA-F]\{6\}\)\"$/\L\1/p" "$1"; }
# tui_edges_readable KIND BG STOP...: `readable` when the KIND reading's
# lowest colour (names or cpu) reads at 4.5:1 or more on BG, else the
# reading.
tui_edges_readable() {
  local got
  got="$(tui_edges_read "$@")" || return
  if [[ $got =~ ^lowest=[0-9a-f]{6}\ ratio=([0-9]+)\.([0-9]{2})$ ]] && ((10#${BASH_REMATCH[1]}${BASH_REMATCH[2]} >= 450)); then
    echo readable
  else
    echo "$got"
  fi
}
tui_edges_launcher() { ipc shell lent | py_reply 'import json,sys; t=json.load(sys.stdin)["tui"]; print(json.dumps([t["launcher"], t["probing"]]))'; }
tui_edges_open() { # LABEL BG
  expect "$1: no TUI window is open" 0 tui_edges_windows
  expect "$1: the widget opens its flyout" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
  expect_poll "$1: the System Monitor flyout is built" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
  click_item panel vgs.sysmon Button "See all" || { fail "$1: See all could not be clicked"; return 1; }
  expect_poll "$1: the floating TUI window maps" 1 tui_edges_windows
  expect "$1: the launcher refused no launch" none tui_edges_refused
  expect_poll "$1: btop runs" running tui_edges_running btop
  expect "$1: the flyout closes" ok ipc shell hide panel vgs.sysmon
  expect_poll "$1: btop draws with the applied main_bg #$2" drawn tui_edges_read drawn "$2"
}
tui_edges_close() { # LABEL
  local box address
  box="$(tui_edges_box)" || box=none
  read -r address _ <<<"$box"
  [[ $address == 0x* ]] || { fail "$1: the TUI window's address is unreadable: $box"; return 1; }
  expect "$1: a close dispatch aimed at the TUI window answers ok" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  expect_poll "$1: the TUI window is gone" 0 tui_edges_windows
  # Ghostty quits with its last window (quit-after-last-window-closed), so
  # the next launch starts a Ghostty that reads its configuration again.
  expect_poll "$1: Ghostty has quit" absent tui_edges_running ghostty
  expect_poll "$1: the core saw the run end" idle key_idle vgs.sysmon/btop
}
scene_tui-edges() { # MODE
  local mode="$1" tool real state="$home/.local/state/vgshell/theme" bg box band before_box status free used light key names cpu
  local light_dir="$home/.config/vgshell/themes/flexoki-light"
  for tool in xdg-terminal-exec ghostty btop; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      printf 'sandbox-shots: scene=tui-edges mode=%s status=not-measured missing=%s\n' "$mode" "$tool"
      unmeasured=$((unmeasured + 1))
      return 0
    fi
  done
  [[ ! -e $shim/btop ]] || { fail "tui-edges: the sysmon scenes' btop stand-in shadows btop"; return; }
  real="$(command -v xdg-terminal-exec)"
  [[ $real != "$tui_terminal" ]] || { fail "tui-edges: the host's xdg-terminal-exec resolves to the stand-in"; return; }
  {
    printf '#!/usr/bin/env bash\n'
    printf 'script=%q refused=%q\n' "$repo/shell/plugins/vgs.sysmon/tui/btop.sh" "$sandbox/tui-edges.refused"
    cat <<'EOF'
plugin="" at=""
args=("$@")
for ((i = 0; i + 1 < ${#args[@]}; i++)); do
  case ${args[i]} in
    --plugin) plugin="${args[i + 1]}" ;;
    --dir) at="${args[i + 1]}" ;;
  esac
done
[[ $plugin == vgs.sysmon && $at == /* && ${!#} == tui/btop.sh && -f $at/tui/btop.sh && ! -L $at/tui/btop.sh ]] &&
  cmp -s -- "$script" "$at/tui/btop.sh" || { printf '%s\n' "$*" >>"$refused"; exit 1; }
EOF
    printf 'exec %q "$@"\n' "$real"
  } >"$tui_terminal.next" && chmod 755 "$tui_terminal.next" && mv -f -- "$tui_terminal.next" "$tui_terminal" || { fail "tui-edges: the terminal launcher could not be put in place"; return; }
  printf 'com.mitchellh.ghostty.desktop\n' >"$home/.config/xdg-terminals.list"
  # Ghostty asks before it closes a window whose program still runs, which
  # would hold the close dispatch below.
  mkdir -p -- "$home/.config/ghostty"
  printf 'confirm-close-surface = false\n' >"$home/.config/ghostty/config"
  mkdir -p -- "$home/.config/btop"
  printf 'color_theme = "vgs"\ntheme_background = true\ntruecolor = true\nmem_graphs = false\n' >"$home/.config/btop/btop.conf"
  expect "System Monitor is enabled" ok ipc shell setPluginEnabled vgs.sysmon true
  expect "System Monitor is placed" ok ipc shell setPluginPlaced vgs.sysmon true
  expect_poll "System Monitor builds its widget" True record_exists vgs.sysmon
  for _ in $(seq 1 25); do [[ $(notice_shown) != null ]] && break; sleep 0.2; done
  close_notices
  # The core probed for xdg-terminal-exec at its start, on the shell's PATH,
  # where the host's stood before any launcher was written.
  expect_poll "tui-edges: the core finds a terminal launcher" '["present", false]' tui_edges_launcher

  cp -R -- "$fixture_targets/btop" "$repo/themes/targets/btop"
  # Under the test-run marker the theme judge refuses every reload hook, so
  # an apply with a target ends partial (3) once the target's files are written.
  status=0; sandbox_vgshell theme apply vgs >/dev/null 2>&1 || status=$?
  expect "btop alone: vgs applies, its reload refused" 3 echo "$status"
  bg="$(sed -n 's/^theme\[main_bg\]="#\([0-9a-fA-F]*\)"$/\1/p' "$state/btop.theme" | tr 'A-F' 'a-f')"
  [[ $bg =~ ^[0-9a-f]{6}$ ]] || { fail "tui-edges: the applied btop.theme names no main_bg"; return; }
  expect "btop alone: Ghostty's theme is not written" absent tui_edges_file "$state/ghostty.conf"
  tui_edges_open "btop alone" "$bg" || return
  band="$(tui_edges_read band)"
  before_box="$(tui_edges_box)"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-alone window=%s band=%s main_bg=%s\n' "$mode" "${before_box#* }" "$band" "$bg"
  read -r -a band <<<"$band"
  expect "btop alone: the band is a colour other than btop's" band tui_edges_band_other "$bg" "${band[@]}"
  expect "btop alone: every side holds a pixel other than btop's background" left,right,top,bottom tui_edges_read sides "$bg" "${band[@]:0:4}"
  take "tui-edges-$mode-btop-alone"
  tui_edges_close "btop alone" || return

  cp -R -- "$fixture_targets/ghostty" "$repo/themes/targets/ghostty"
  status=0; sandbox_vgshell theme apply vgs >/dev/null 2>&1 || status=$?
  expect "btop and Ghostty: vgs applies, their reloads refused" 3 echo "$status"
  expect "btop and Ghostty: Ghostty's background is btop's" "#$bg" sed -n 's/^background = \(#[0-9a-fA-F]*\)$/\L\1/p' "$state/ghostty.conf"
  expect "btop and Ghostty: Ghostty's configuration reads the theme" present tui_edges_file "$home/.config/ghostty/config.ghostty" "config-file = ?$state/ghostty.conf"
  tui_edges_open "btop and Ghostty" "$bg" || return
  box="$(tui_edges_box)"
  expect "btop and Ghostty: the window has the first window's size" "${before_box#* }" echo "${box#* }"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-and-ghostty window=%s band=%s\n' "$mode" "${box#* }" "$(tui_edges_read band)"
  expect "btop and Ghostty: no side holds a pixel other than btop's background" none tui_edges_read sides "$bg" "${band[@]:0:4}"
  free="$(tui_edges_slot vgs color2)" || { fail "tui-edges: vgs names no terminal color2"; return; }
  expect_poll "btop and Ghostty: the Free meter is vgs's terminal.color2 #$free" held tui_edges_read meter "$free"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-and-ghostty theme=vgs main_bg=%s free_meter=%s\n' "$mode" "$bg" "$free"
  take "tui-edges-$mode-btop-and-ghostty"
  tui_edges_close "btop and Ghostty" || return

  light="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tokens"]["palette"]["background"].lstrip("#").lower())' "$repo/themes/catalog/flexoki-light/theme.json")" || { fail "tui-edges: flexoki-light names no palette.background"; return; }
  used="$(tui_edges_slot catalog/flexoki-light color1)" || { fail "tui-edges: flexoki-light names no terminal color1"; return; }
  rm -rf -- "${light_dir:?}"
  sandbox_vgshell theme install flexoki-light >/dev/null || { fail "tui-edges: flexoki-light does not install"; return; }
  status=0; sandbox_vgshell theme apply flexoki-light >/dev/null 2>&1 || status=$?
  expect "btop light: flexoki-light applies, its reloads refused" 3 echo "$status"
  expect "btop light: the applied main_bg is flexoki-light's palette.background" "$light" sed -n 's/^theme\[main_bg\]="#\([0-9a-fA-F]*\)"$/\L\1/p' "$state/btop.theme"
  tui_edges_open "btop light" "$light" || return
  expect_poll "btop light: the Used meter is flexoki-light's terminal.color1 #$used" held tui_edges_read meter "$used"
  names=("$light")
  for key in inactive_fg process_start process_mid process_end; do names+=("$(tui_edges_key "$state/btop.theme" "$key")"); done
  [[ ${names[*]} =~ ^[0-9a-f]{6}( [0-9a-f]{6}){4}$ ]] || { fail "tui-edges: the applied btop.theme lacks a process colour: ${names[*]}"; return; }
  expect_poll "btop light: every program name and MemB colour reads at 4.5:1 or more on main_bg" readable tui_edges_readable names "${names[@]}"
  cpu=("$light")
  for key in cpu_start cpu_mid cpu_end temp_start temp_mid temp_end; do cpu+=("$(tui_edges_key "$state/btop.theme" "$key")"); done
  [[ ${cpu[*]} =~ ^[0-9a-f]{6}( [0-9a-f]{6}){6}$ ]] || { fail "tui-edges: the applied btop.theme lacks a CPU or temperature colour: ${cpu[*]}"; return; }
  expect_poll "btop light: every per-core percentage and temperature colour reads at 4.5:1 or more on main_bg" readable tui_edges_readable cpu "${cpu[@]}"
  printf 'sandbox-shots: tui-edges mode=%s case=btop-flexoki-light theme=flexoki-light main_bg=%s used_meter=%s names=%s cpu=%s\n' "$mode" "$light" "$used" "$(tui_edges_read names "${names[@]}")" "$(tui_edges_read cpu "${cpu[@]}")"
  take "tui-edges-$mode-btop-flexoki-light"
  tui_edges_close "btop light" || return
  rm -rf -- "${light_dir:?}"

  rm -rf -- "${repo:?}/themes/targets/btop" "${repo:?}/themes/targets/ghostty"
  if [[ -f $tui_terminal_written ]]; then cp -- "$tui_terminal_written" "$tui_terminal"; else rm -f -- "$tui_terminal"; fi
  themes_restore "$mode" "the TUI edge shots"
}

# Title-block spacing uses the actual Pane geometry, including the next
# rendered item, so the capture log states pixels rather than a font guess.
flyout_title_measure() { # MODE HOST ID
  local measured token title
  token="$(ipc smoke themeValue stack.titleSpace)" || { fail "the title token is unreadable"; return; }
  title="$(ipc smoke readDescendant "$2" "$3" Pane title)" || { fail "the $3 title is unreadable"; return; }
  measured="$(ipc smoke descendantGeometry "$2" "$3" | py_reply '
import json,sys
rows=json.load(sys.stdin)
if not isinstance(rows,list):
    print("absent")
    sys.exit(0)
pane=next((i for i,row in enumerate(rows) if row.get("type")=="Pane"),None)
if pane is None:
    print("absent")
    sys.exit(0)
children=[i for i,row in enumerate(rows) if row.get("parent")==pane]
if len(children)<5:
    print("partial")
    sys.exit(0)
block,header,scroll,footer=(children[i] for i in [0,2,3,4])
def within(index,parent):
    at=rows[index].get("parent",-1)
    while at>=0:
        if at==parent: return True
        at=rows[at].get("parent",-1)
    return False
column=next((i for i,row in enumerate(rows) if row.get("type")=="QQuickColumn" and within(i,scroll)),None)
body=None if column is None else next((i for i,row in enumerate(rows) if row.get("parent")==column and row.get("visible") and row["box"][3]>0),None)
following=header if rows[header]["box"][3]>0 else footer if body is None else body
box=rows[block]["box"]
print(json.dumps({"paneBox":rows[pane]["box"],"titleBlockBox":box,"titleGap":rows[following]["box"][1]-box[1]-box[3]}))
')" || { fail "the $3 title geometry is unreadable"; return; }
  printf 'sandbox-shots: title-geometry source=%s theme=%s id=%s title=%s token=%s value=%s\n' "$capture_source" "$1" "$3" "$title" "$token" "$measured"
  expect "the $3 rendered title gap equals its token" True py_reply 'import json,sys; d=json.load(sys.stdin); print(isinstance(d,dict) and d.get("titleGap") == float(sys.argv[1]) and d.get("titleGap",0)>0)' "$token" <<<"$measured"
}
scene_flyout-titles() { # MODE
  local mode="$1"
  tree_rescan "the System Monitor stand-in is scanned"
  expect "System Monitor enables for its title shot" ok ipc shell setPluginEnabled vgs.sysmon true
  sysmon_shot_settings 7 true true percent false
  sysmon_shot_fixture normal
  expect "System Monitor opens for its title shot" ok ipc smoke invokeInstance "$(bar_key)" vgs.sysmon toggle ''
  expect_poll "System Monitor draws its title" '"System Monitor"' ipc smoke readDescendant panel vgs.sysmon Pane title
  park_pointer
  flyout_title_measure "$mode" panel vgs.sysmon
  take_posed "flyout-titles-$mode-system-monitor-opened"
  expect "System Monitor closes after its title shot" ok ipc shell hide panel vgs.sysmon

  devices_ready title-shot || return 0
  device_reply systemctl 0 $'LoadState=loaded\nActiveState=active' show --property=LoadState --property=ActiveState NetworkManager.service
  device_reply nmcli 0 'org.freedesktop.NetworkManager.network-control:yes' -t -f PERMISSION,VALUE general permissions
  expect "Network enables for its title shot" ok ipc shell setPluginEnabled vgs.network true
  expect "Network refreshes its title-shot replies" ok ipc vgs.network invoke refresh ''
  expect_poll "Network reads its allowed permission" '"allowed"' ipc smoke readInstance service vgs.network access
  expect_poll "Network reads its running service" '"running"' ipc smoke readInstance service vgs.network serviceState
  expect "Network is placed for its title shot" ok ipc shell setPluginPlaced vgs.network true
  expect_poll "Network builds its title-shot widget" True record_exists vgs.network
  click_centre "$(bar_key)" vgs.network || fail "Network did not open from its widget"
  expect_poll "Network draws its title" '"Network"' ipc smoke readDescendant panel vgs.network Pane title
  park_pointer
  flyout_title_measure "$mode" panel vgs.network
  take_posed "flyout-titles-$mode-network-opened"
  expect "Network closes after its title shot" ok ipc shell hide panel vgs.network
  expect "Network disables after its title shot" ok ipc shell setPluginEnabled vgs.network false
  device_reply_clear nmcli
  device_reply_clear systemctl

  devices_audio_play
  expect "Sound enables for its title shot" ok ipc shell setPluginEnabled vgs.sound true
  expect "Sound is placed for its title shot" ok ipc shell setPluginPlaced vgs.sound true
  expect_poll "Sound builds its title-shot widget" True record_exists vgs.sound
  click_centre "$(bar_key)" vgs.sound || fail "Sound did not open from its widget"
  title_sound_stream() { ipc smoke itemTexts panel vgs.sound FormRow | py_reply 'import json,sys; print(str(any("Smoke Player" in text for row in json.load(sys.stdin) for text in row)).lower())'; }
  expect_poll "Sound draws its test stream" true title_sound_stream
  expect_poll "Sound draws its title" '"Sound"' ipc smoke readDescendant panel vgs.sound Pane title
  park_pointer
  flyout_title_measure "$mode" panel vgs.sound
  take_posed "flyout-titles-$mode-sound-opened"
  expect "Sound closes after its title shot" ok ipc shell hide panel vgs.sound
  expect "Sound disables after its title shot" ok ipc shell setPluginEnabled vgs.sound false
  kill -- "-$devices_player_pid" 2>/dev/null || true

  expect "Updates opens its window for its title shot" ok ipc shell summon window vgs.updates '{}'
  expect_poll "Updates draws its title" '"Updates"' ipc smoke readDescendant window vgs.updates Pane title
  park_pointer
  flyout_title_measure "$mode" window vgs.updates
  take_posed "flyout-titles-$mode-updates-opened"
  expect "Updates closes after its title shot" ok ipc shell hide window vgs.updates

  # These controls have both a System page and their own titled flyout.
  # Use each actual panel entry point, including the device stand-ins the
  # preceding title scene readied, rather than judging only its System page.
  local id label
  for id in vgs.mouse vgs.keyboard vgs.displays; do
    case $id in
      vgs.mouse) label=Mouse ;;
      vgs.keyboard) label=Keyboard ;;
      vgs.displays) label=Displays ;;
    esac
    expect "$label enables for its title shot" ok ipc shell setPluginEnabled "$id" true
    expect "$label opens for its title shot" ok ipc shell summon panel "$id" '{}'
    expect_poll "$label draws its title" "\"$label\"" ipc smoke readDescendant panel "$id" Pane title
    park_pointer
    flyout_title_measure "$mode" panel "$id"
    take_posed "flyout-titles-$mode-${id#vgs.}-opened"
    expect "$label closes after its title shot" ok ipc shell hide panel "$id"
    expect "$label disables after its title shot" ok ipc shell setPluginEnabled "$id" false
  done
}

# The real Settings actions, with only key presence stood in. The runner
# reads and publishes the Google Drive rows; no credential or sync runs.
# Capture the drawn link geometry through the existing smoke IPC readers.
link_icons_geometry() { # MODE SITE HOST ID TYPE TEXT
  local mode="$1" site="$2" host="$3" id="$4" type="$5" text="$6" prefix theme
  prefix="$SHOT_DIR/geometry-$mode-$site"
  theme="$(ipc smoke themeName)" || { fail "the link geometry theme is unreadable"; return; }
  printf '%s\t%s\t%s\t%s\t%s\n' "$site" "$mode" "$capture_source" "$scale" "$theme" >>"$SHOT_DIR/geometry-states.tsv"
  ipc smoke itemValues "$host" "$id" RowAction 'text,tone,marked,visible,enabled,contentItem.y,contentItem.children.0.y,contentItem.children.0.height,contentItem.children.0.painted,contentItem.children.1.y,contentItem.children.1.baselineOffset,contentItem.children.1.xCentre,contentItem.children.1.capCentre,contentItem.children.1.font.family,contentItem.children.1.font.pixelSize' >"$prefix-actions.json"
  ipc smoke itemValues "$host" "$id" Label 'text,y,height,baselineOffset,xCentre,capCentre,font.family,font.pixelSize' >"$prefix-labels.json"
  ipc smoke itemValues "$host" "$id" Icon 'name,y,height,painted' >"$prefix-icons.json"
  ipc smoke textInk "$host" "$id" Label >"$prefix-ink.json"
  ipc smoke windowGeometry "$host" "$id" "$type" "$text" >"$prefix-box.json"
}
link_icons_jarvis_shots() { # MODE
  local mode="$1"
  expect "Jarvis enables for actual Remove key shots" ok ipc shell setPluginEnabled vgs.jarvis true
  expect_poll "the fixture Jarvis daemon is ready for actual Remove key" ready jarvis_started
  close_notices
  plugin_page_shots "$mode" vgs.jarvis "link-icons-$mode-jarvis-details" details
  jarvis_label_shot "link-icons-$mode-jarvis-key" 'API keys'
  page_state_record "link-icons-$mode-jarvis-key" "$mode" vgs.jarvis
  link_icons_geometry "$mode" jarvis-key "$settings_kind" vgs.settings RowAction 'Remove key'
  expect "Jarvis disables after actual Remove key shots" ok ipc shell setPluginEnabled vgs.jarvis false
}
link_icons_keys_ready() {
  ipc vgs.google-drive invoke status '' | py_reply 'import json,sys; row=json.load(sys.stdin); print(isinstance(row,dict) and row.get("cloudKeys",{}).get("tone")=="ok")'
}
link_icons_source_shots() { # MODE
  local mode="$1" theme source
  expect "Themes enables for the source link shots" ok ipc shell setPluginEnabled vgs.themes true
  expect "the wallpaper browser opens for the source link" ok ipc shell summon overlay vgs.themes '{"view":"wallpapers"}'
  expect_poll "the wallpaper source link is loaded" true ipc smoke readDescendant overlay vgs.themes WallpaperView loaded
  expect_poll "the wallpaper source starts on its theme" '"theme"' ipc smoke readDescendant overlay vgs.themes WallpaperView source
  theme="$(ipc smoke themeName)" || { fail "the source link theme is unreadable"; return; }
  source="$(ipc smoke readDescendant overlay vgs.themes WallpaperView source)" || { fail "the source link state is unreadable"; return; }
  park_pointer
  take "link-icons-$mode-source"
  link_icons_geometry "$mode" wallpaper-source overlay vgs.themes Label "Show all"
  word_hover_shot "link-icons-$mode-source-hover" "Show all"
  printf '%s\t%s\t%s\t%s\t%s\n' "link-icons-$mode-source" "$mode" "$capture_source" "$theme" "$source" >>"$SHOT_DIR/link-view-states.tsv"
  expect "the wallpaper browser closes after source link shots" ok ipc shell hide overlay vgs.themes
}
link_icons_review_shots() { # MODE
  local original
  original="$(declare -f cs_shots)" || { fail "the Google Drive capture helper is absent"; return; }
  # Keep the existing runner's complete state sequence, capturing only the
  # real review popover. The original scene and its helper stay unchanged.
  cs_shots() {
    local mode="$1" state="$2" want="$3" fields=(cause) theme
    if [[ $# -gt 3 ]]; then want+=" $4"; fields+=(kind); fi
    expect "Google Drive reads its record for $state" ok ipc vgs.google-drive invoke refresh ''
    expect_poll "Google Drive publishes $state for link shots" "$want" cs_code "${fields[@]}"
    [[ $state == 8-review ]] || return 0
    cs_popover "$mode" "$state"
    theme="$(ipc smoke themeName)" || { fail "the review link theme is unreadable"; return; }
    printf '%s\t%s\t%s\t%s\t%s\n' "googledrive-$mode-$state-popover" "$mode" "$capture_source" "$theme" "$want" >>"$SHOT_DIR/link-view-states.tsv"
  }
  scene_googledrive "$1"
  eval "$original"
}
scene_link-icons() { # MODE
  local mode="$1" id tab image
  sentinel_stand_over "$shim/secret-tool" <<'LINKKEYS'
#!/usr/bin/env bash
if [[ ${1:-} == search ]]; then
  if [[ ${3:-} == vgs-google-drive && ${5:-} =~ ^(client-id|client-secret|token)$ ]]; then
    printf '[/1]\nlabel = Sandbox key\nsecret = sandbox\n'
    printf 'attribute.service = vgs-google-drive\nattribute.account = %s\n' "$5" >&2
    [[ $5 != token ]] || printf 'attribute.user = sandbox@example.com\n' >&2
  fi
  exit 0
fi
[[ ${1:-} != lookup ]] || exit 1
exit 1
LINKKEYS
  automations_stand_ins "$sandbox/link-icons-systemd"
  mkdir -p "$home/.config/vgshell/plugins/acme.probe"
  cp -R -- "$fixtures/acme.probe/." "$home/.config/vgshell/plugins/acme.probe/"
  tree_rescan "the link icon fixture is scanned"
  expect "Settings enables for link icon shots" ok ipc shell setPluginEnabled vgs.settings true
  expect "Google Drive enables for link icon shots" ok ipc shell setPluginEnabled vgs.google-drive true
  close_notices
  expect "Settings opens for link icon shots" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "Settings maps for link icon shots" 1 settings_count
  expect_poll "Google Drive publishes its stored key presence" True link_icons_keys_ready
  for tab in setup details manage; do
    id=vgs.google-drive
    [[ $tab != manage ]] || id=acme.probe
    image="link-icons-$mode-$tab"
    if [[ $tab == manage ]]; then
      plugin_page_shots "$mode" "$id" "$image" details
    else
      plugin_page_shots "$mode" "$id" "$image" "$tab"
    fi
    if [[ $tab == setup ]]; then
      link_icons_geometry "$mode" google-remove "$settings_kind" vgs.settings RowAction Remove
    elif [[ $tab == details ]]; then
      link_icons_geometry "$mode" google-signout "$settings_kind" vgs.settings RowAction 'Sign out'
    fi
  done
  link_icons_jarvis_shots "$mode"
  settings_close
  expect "Google Drive disables after link icon shots" ok ipc shell setPluginEnabled vgs.google-drive false
  automations_stand_ins_restore "$sandbox/link-icons-systemd"
  sentinel_restore "$shim/secret-tool"
  link_icons_source_shots "$mode"
  link_icons_review_shots "$mode"
}

# terminal_world_style WORLD: the capture theme's gum target rendered under
# WORLD/state/vgshell/theme and a WORLD/kitty.conf in the theme's colours,
# with no theme apply or reload; WORLD/bin, the terminal's own commands,
# made empty. Shared by the scenes that shoot a real TUI in kitty.
terminal_world_style() { # WORLD
  mkdir -p -- "$1/state/vgshell/theme" "$1/bin"
  node - "$repo" "$theme_file" "$1" "$fixture_targets/gum" <<'TERMINALSTYLE'
const fs=require('node:fs'),path=require('node:path');
const [repo,theme,world,dir]=process.argv.slice(2),load=require(path.join(repo,'bin/lib/qml-library.js')).load;
const logic=load(path.join(repo,'shell/Commons/ThemeLogic.js')),tokens=load(path.join(repo,'shell/Commons/Tokens.js')).TOKENS;
const render=require(path.join(repo,'bin/lib/theme-render.js'));
const pkg=logic.accept(tokens,fs.readFileSync(theme,'utf8'));
if(!pkg.ok)throw new Error(logic.refusalLine(pkg));
const terminal=logic.acceptTerminal(fs.readFileSync(path.join(repo,'themes',pkg.name==='vgs'?'vgs':'catalog/'+pkg.name,'terminal.json'),'utf8'));
if(!terminal.ok || terminal.slots===null)throw new Error('the capture theme has no terminal palette');
const judged=render.acceptTarget(logic,'gum',fs.readFileSync(path.join(dir,'target.json'),'utf8'));
if(!judged.ok)throw new Error(render.refusalLine('gum',judged));
const target=judged.target,templates=new Map(target.files.map(file=>[file.template,fs.readFileSync(path.join(dir,file.template),'utf8')]));
const result=render.renderTarget(logic,tokens,target,templates,{values:pkg.values,slots:terminal.slots,curated:new Map(),installed:false});
if(!result.ok)throw new Error(render.refusalLine('gum',result));
for(const file of result.files)fs.writeFileSync(path.join(world,'state/vgshell/theme',file.destination),file.bytes);
const color=key=>'#'+pkg.values.color[key].slice(1,7);
fs.writeFileSync(path.join(world,'kitty.conf'),`background ${color('background')}\nforeground ${color('text')}\nconfirm_os_window_close 0\nshell_integration disabled\nenable_audio_bell no\n`);
TERMINALSTYLE
}
# terminal_world_gum WORLD VERB: WORLD/bin/gum, the real gum that first
# makes WORLD/drawn when it is asked VERB, the question the shot waits for.
terminal_world_gum() { # WORLD VERB
  local gum_bin
  gum_bin="$(command -v gum)" || { fail "terminal_world_gum: gum is missing"; return 1; }
  {
    printf '#!/usr/bin/env bash\nset -euo pipefail\n'
    printf 'marker=%q gum=%q verb=%q\n' "$1/drawn" "$gum_bin" "$2"
    printf '[[ ${1:-} != "$verb" ]] || : >"$marker"\nexec "$gum" "$@"\n'
  } >"$1/bin/gum" && chmod 755 "$1/bin/gum"
}
# terminal_shot WORLD NAME APP_ID TITLE ARGV...: kitty in WORLD's colours,
# with WORLD/bin first on its PATH, of class APP_ID and title TITLE,
# running ARGV, shot as NAME once WORLD/drawn exists and the window maps,
# then closed. A stand-in in WORLD/bin makes WORLD/drawn through
# $TERMINAL_SHOT_READY or the gum terminal_world_gum writes.
terminal_shot() { # WORLD NAME APP_ID TITLE ARGV...
  local world="$1" name="$2" app_id="$3" title="$4" kitty_bin address
  shift 4
  kitty_bin="$(command -v kitty)" || { fail "$name: kitty is missing"; return 1; }
  rm -f -- "${world:?}/drawn"
  spawn_display "$world/$name.log" "${shell_env[@]}" PATH="$world/bin:$shell_start_path" TERM=xterm-256color XDG_STATE_HOME="$world/state" TERMINAL_SHOT_READY="$world/drawn" -- \
    "$kitty_bin" --config "$world/kitty.conf" --class "$app_id" --title "$title" "$@" || return 1
  terminal_shot_ready() {
    [[ -e $world/drawn ]] || { echo waiting; return; }
    hypr -j clients | py_reply 'import json,sys; print("ready" if any(c["class"]==sys.argv[1] and c["mapped"] for c in json.load(sys.stdin)) else "waiting")' "$app_id"
  }
  expect_poll "the $title terminal draws its question" ready terminal_shot_ready
  # The marker is made just before the last write reaches the terminal,
  # and nothing reads kitty's cells back, so the shot waits a second for
  # kitty to draw that write.
  sleep 1
  park_pointer
  take_posed "$name"
  address="$(hypr -j clients | py_reply 'import json,sys; rows=[c for c in json.load(sys.stdin) if c["class"]==sys.argv[1] and c["mapped"]]; print(rows[0]["address"] if len(rows)==1 else "none")' "$app_id")" || return 1
  [[ $address == 0x* ]] || { fail "the $title terminal window is unreadable"; return 1; }
  expect "the $title terminal closes" ok hypr dispatch "hl.dsp.window.close({ window = \"address:$address\" })"
  rm -f -- "${world:?}/drawn"
  expect_poll "the $title terminal is gone" waiting terminal_shot_ready
}

# The first shot is the bare desktop; every later shot must differ from the
# one before it, which is what proves grim reads the frame being drawn now.
scene_package-review-terminal() { # MODE
  local mode="$1" world="$sandbox/package-review-terminal-$1"
  terminal_world_style "$world" || { fail "the review terminal colours could not be rendered"; return; }
  cat >"$world/owner" <<'REVIEWOWNER'
#!/usr/bin/env bash
case "${1:-}" in
  review-settings-read) printf '%s\n' '{"version":1,"text":null,"settings":{"agent":"","command":""}}' ;;
  review-settings-agents) printf 'claude\tClaude Code\tfound\ncodex\tCodex\tfound\n' ;;
  review-settings-account) printf 'automatic\n' ;;
  *) exit 70 ;;
esac
REVIEWOWNER
  chmod 755 "$world/owner"
  terminal_world_gum "$world" choose || return
  terminal_shot "$world" "package-review-terminal-$mode-header" org.vgs.tui.tall 'Package review choices' \
    "$repo/bin/vgshell-tui" present --presentation plain -- "$repo/bin/lib/pkg-review.sh" settings "$world/owner" || return
  printf '%s\t%s\t%s\n' "$mode" "$capture_source" 'real editor in kitty; read-only owner fixture; no desktop entrypoint or package operation' >>"$SHOT_DIR/package-review-terminal-states.tsv"
}

# Agent Debug, vgs.agent-debug, the real plugin on the branch, each moment
# the approved VGS-2260 sheets draw: its Settings tab with no agent, with
# the Agent select open, with Claude Code, with two muted programs and the
# pointer on an Unmute, and off; its Setup tab, then with gum missing; its
# Details tab watching and stopped, with the Crash watch info; a crash
# toast at rest and on hover, a failed setup task's toast above it at rest
# and with the pointer on it, and the Inbox with both; and its crash
# Diagnose, task Diagnose and Unmute terminals in kitty.
# A stand-in journalctl in the shell's own PATH directory follows an empty
# journal the scene writes one crash line to, which the service tells
# through the sandbox's notification server. The failed task is a copy of
# the acme.needs fixture whose three missing commands map to the sheet's
# printer packages: a stand-in bin/vgshell-pkg answers detection with
# pacman, and the stand-in terminal ends the install with code 1, so no
# package step runs. claude and codex on the shell's PATH are empty
# stand-ins the scan finds, and the Diagnose terminal's claude is a
# stand-in that prints the prompt the script hands it. No real agent,
# crash, journal read or install runs.
agent_debug_status() { ipc smoke statusValues vgs.agent-debug | py_reply 'import json,sys; v=json.load(sys.stdin); print(json.dumps(v.get(sys.argv[1])))' "$1"; }
agent_debug_watch() { agent_debug_status watch | py_reply 'import json,sys; v=json.load(sys.stdin); print(v["text"] if v else "unpublished")'; }
agent_debug_muted_count() { agent_debug_status muted | py_reply 'import json,sys; print(len(json.load(sys.stdin) or []))'; }
agent_debug_select_open() { ipc smoke itemValues "$settings_kind" vgs.settings Select listOpen | py_reply 'import json,sys; print(any(v.get("listOpen") is True for v in json.load(sys.stdin)))'; }
agent_debug_dialog() { ipc smoke popupItemGeometry window vgs.settings Dialog "$1" Button Close | py_reply 'import sys; print("shown" if sys.stdin.read().strip().startswith("[") else "absent")'; }
# The ended record of acme.needs' failed install, as the core lends it, or
# `absent`.
agent_debug_record() { ipc shell lent | py_reply 'import json,sys; f=json.load(sys.stdin)["notices"]["failures"].get("acme.needs"); print(f["path"] if f and f["path"] else "absent")'; }
# agent_debug_dialog_close TITLE: a click on the info dialog's Close
# button, the dialog's own control (InfoButton's Dialog).
agent_debug_dialog_close() {
  local rect x y
  rect="$(ipc smoke popupItemGeometry window vgs.settings Dialog "$1" Button Close)" && [[ $rect == \[* ]] || return 1
  read -r x y < <(at_centre "$settings_surface" "$rect") || return 1
  hover "$((x + 1))" "$y" || return 1
  click "$x" "$y"
}
# agent_debug_unset_agent: the `agent` setting taken out of the plugin's
# row in the user file, since the Settings window is closed by then, so the
# next mode starts with no agent.
agent_debug_unset_agent() {
  python3 - "$home/.config/vgshell/shell.json" <<'ADUNSET'
import json, os, sys
path = sys.argv[1]
data = json.load(open(path))
for row in data.get("plugins", []):
    if isinstance(row, dict) and row.get("id") == "vgs.agent-debug":
        row.pop("agent", None)
json.dump(data, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
ADUNSET
}
# agent_debug_toast_shots NAME TITLE: the toasts as they show, shot as NAME,
# then with the pointer on the card titled TITLE, shot as NAME-hover.
agent_debug_toast_shots() { # NAME TITLE
  local at
  take "$1"
  at="$(card_centre "$2")" || at=""
  if [[ -n $at ]]; then
    # shellcheck disable=SC2086
    hover $at || fail "the hover over the $2 toast failed"
    expect_poll "the $2 toast reports the pointer" True card_hovered "$2"
    take_posed "$1-hover"
  else
    fail "the $2 toast has no card"
  fi
  park_pointer
}
scene_agent-debug() { # MODE
  local mode="$1" world="$sandbox/agent-debug-$1" follower field x y needs="$home/.config/vgshell/plugins/acme.needs" pkg_real record
  terminal_world_style "$world" || { fail "the Agent Debug terminal colours could not be rendered"; return; }
  : >"$world/journal.jsonl"
  : >"$world/journalctl.calls"
  cat >"$shim/journalctl" <<EOF
#!/usr/bin/env bash
: >"$world/journal.jsonl"
printf '%s\n' "\$\$" >>"$world/journalctl.calls"
exec tail -n +1 -F -- "$world/journal.jsonl"
EOF
  for agent in claude codex; do printf '#!/bin/sh\nexit 0\n' >"$shim/$agent"; done
  # The Diagnose terminal's agent: its name as a header, then the prompt,
  # its last argument, and the shot marker.
  cat >"$world/bin/claude" <<'EOF'
#!/usr/bin/env bash
printf '\033[H\033[2J\033[1mClaude Code\033[0m\n\n'
first=1
while IFS= read -r line; do
  if (( first )); then printf '> %s\n' "$line"; first=0; else printf '  %s\n' "$line"; fi
done <<<"${!#}"
: >"$TERMINAL_SHOT_READY"
read -r -s -n 1 _ || true
EOF
  chmod 755 "$shim/journalctl" "$shim/claude" "$shim/codex" "$world/bin/claude"
  terminal_world_gum "$world" confirm || return
  # The failed task: acme.needs under its own id, its three missing
  # commands mapped to the sheet's packages.
  install_plugin_copy acme.needs acme.needs "Acme Sync"
  python3 - "$needs/manifest.json" <<'ADNEEDS'
import json, sys
path = sys.argv[1]
doc = json.load(open(path))
doc["requirements"] = [{"command": "vgs-smoke-" + name, "packages": {"pacman": name}, "purpose": "A command the fixture runs"}
                       for name in ("cups", "cups-pk-helper", "system-config-printer")]
json.dump(doc, open(path, "w"))
ADNEEDS
  pkg_real="$world/vgshell-pkg.real"
  cp -- "$repo/bin/vgshell-pkg" "$pkg_real"
  pkg_stub '{"primary":{"id":"pacman","binary":"pacman"},"overlays":[],"sources":[]}'
  terminal_stand_in
  terminal_fails_install
  tree_rescan "the Agent Debug stand-ins and acme.needs are scanned"
  expect "Settings enables for the Agent Debug shots" ok ipc shell setPluginEnabled vgs.settings true
  # Off and on again, so each mode's service starts with no crash in its
  # one-a-minute window.
  expect "Agent Debug turns off before its shots" ok ipc shell setPluginEnabled vgs.agent-debug false
  expect_poll "Agent Debug is gone before its shots" False record_exists vgs.agent-debug
  expect "Agent Debug is on for its shots" ok ipc shell setPluginEnabled vgs.agent-debug true
  expect_poll "Agent Debug is built" True record_exists vgs.agent-debug
  notes_on "the Agent Debug shots"
  expect "the Settings window opens for Agent Debug" ok ipc shell summon "$settings_kind" vgs.settings '{}'
  expect_poll "the Settings window maps for Agent Debug" 1 settings_count
  expect_poll "Crash watch reads Off with no agent" Off agent_debug_watch
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-unset" settings
  # The Agent select open on the found agents.
  if field="$(ipc smoke invokeInstance "$settings_kind" vgs.settings fieldGeometry '{"id":"vgs.agent-debug","key":"agent"}')" && [[ $field == \[* ]] \
    && read -r x y < <(at_centre "$settings_surface" "$(python3 -c 'import json,sys; r=json.loads(sys.argv[1]); h=json.loads(sys.argv[2]); print(json.dumps([r[0] + r[2] - 40, r[1], 40, h]))' "$field" "$(ipc smoke themeValue row.height)")") \
    && hover "$((x - 1))" "$y" && click "$x" "$y"; then
    expect_poll "the Agent select opens its list" True agent_debug_select_open
    take_posed "agent-debug-$mode-settings-select-open"
    type_keys -k Escape || fail "sending Escape to the Agent select failed"
    expect_poll "the Agent select closes its list" False agent_debug_select_open
  else
    fail "the Agent field is unreadable: ${field:-}"
  fi
  park_pointer
  expect "Claude Code is chosen" ok ipc smoke invokeInstance "$settings_kind" vgs.settings applySetting '{"id":"vgs.agent-debug","key":"agent","value":"claude"}'
  expect_poll "Crash watch reads Watching" Watching agent_debug_watch
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-claude" settings
  expect "firefox is muted" ok ipc vgs.agent-debug invoke mute firefox
  expect "Web Content is muted" ok ipc vgs.agent-debug invoke mute "Web Content"
  expect_poll "two muted programs are published" 2 agent_debug_muted_count
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-muted" settings
  # Unmute is a small button under its program (ContentRow `actions`).
  hover_on "the pointer rests on the Unmute button" "$settings_kind" vgs.settings Button Unmute "$settings_surface" \
    && take_posed "agent-debug-$mode-settings-muted-unmute-hover"
  park_pointer
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-setup" setup
  # Setup with gum missing: the sandbox shell's gum is the device stand-in
  # in $shim (scripts/smoke/devices.sh), and the stand-in registry keeps the
  # host's gum off its PATH, so moving the stand-in aside for one scan makes
  # gum missing; it goes back before the terminals.
  if [[ -f $shim/gum ]]; then
    mv -- "$shim/gum" "$world/gum.aside"
    tree_rescan "gum leaves the shell's PATH for the Tools step"
    plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-setup-gum-missing" setup
    mv -- "$world/gum.aside" "$shim/gum"
    tree_rescan "gum is back on the shell's PATH"
  else
    fail "the shell's PATH holds no gum stand-in to take away"
  fi
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-details-watching" details
  # The follower's end: Crash watch reads Stopped.
  follower="$(tail -n 1 -- "$world/journalctl.calls")"
  if [[ $follower =~ ^[0-9]+$ ]] && tr '\0' ' ' <"/proc/$follower/cmdline" 2>/dev/null | grep -q -F -- "$world/journal.jsonl"; then
    kill "$follower"
    expect_poll "Crash watch reads Stopped" Stopped agent_debug_watch
  else
    fail "the follower's tail is unreadable: ${follower:-none}"
  fi
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-details-stopped" details
  if settings_press --type InfoButton "About Crash watch" Field "Crash watch"; then
    expect_poll "the Crash watch info opens" shown agent_debug_dialog "Crash watch"
    park_pointer
    take_posed "agent-debug-$mode-details-stopped-info"
    agent_debug_dialog_close "Crash watch" || fail "the click on the Crash watch info's Close failed"
    expect_poll "the Crash watch info closes" absent agent_debug_dialog "Crash watch"
  else
    fail "the Crash watch info button could not be pressed"
  fi
  # The page of a plugin that is off, as the core draws it.
  expect "Agent Debug turns off for its off page" ok ipc shell setPluginEnabled vgs.agent-debug false
  expect_poll "Agent Debug is gone for its off page" False record_exists vgs.agent-debug
  plugin_page_shots "$mode" vgs.agent-debug "agent-debug-$mode-settings-off" settings
  expect "Agent Debug turns on again" ok ipc shell setPluginEnabled vgs.agent-debug true
  expect_poll "Crash watch reads Watching again" Watching agent_debug_watch
  settings_close
  expect "the history is empty before the toasts" ok notes clear-history
  expect "toasts are not silenced" off notes silence off
  # A crash of a program that is not muted, whose critical toast stays,
  # then the failed setup task's toast above it, then both in the Inbox.
  printf '%s\n' '{"COREDUMP_COMM":"code","COREDUMP_PID":"48213","COREDUMP_EXE":"/usr/lib/code/code","COREDUMP_SIGNAL_NAME":"SIGSEGV","COREDUMP_TIMESTAMP":"1793742000123456"}' >>"$world/journal.jsonl"
  expect_poll "the crash toast is on screen" 1 on_screen
  agent_debug_toast_shots "agent-debug-$mode-crash-toast" "code crashed"
  expect "enabling acme.needs raises its notice" ok ipc shell setPluginEnabled acme.needs true
  expect_poll "the acme.needs notice holds the keyboard" true ipc smoke noticeFocused
  type_keys -k Return || fail "sending Return to the acme.needs notice failed"
  expect_poll "the failed install's toast is on screen above the crash's" 2 on_screen
  agent_debug_toast_shots "agent-debug-$mode-task-toast" "Could not install tools"
  expect "the Inbox opens on both notifications" ok notes inbox
  expect_poll "the panel is the Inbox" '"inbox"' ipc smoke readInstance service vgs.notifications panelMode
  take "agent-debug-$mode-inbox"
  expect "the Inbox closes" ok notes close
  notes_clear "the Agent Debug toasts"
  expect "the Agent Debug history clears" ok notes clear-history
  record="$(agent_debug_record)" || record=absent
  [[ $record != absent ]] || fail "the failed install's ended record is not lent"
  terminal_shot "$world" "agent-debug-$mode-diagnose" org.vgs.tui.wide "VGS · Diagnose" \
    "$repo/bin/vgshell-tui" present --presentation plain --plugin vgs.agent-debug --dir "$repo/shell/plugins/vgs.agent-debug" -- \
    tui/diagnose.sh claude crash code 48213 SIGSEGV "$(date -d @1793742000 +%Y-%m-%dT%H:%M:%S%:z)" /usr/lib/code/code
  terminal_shot "$world" "agent-debug-$mode-diagnose-task" org.vgs.tui.wide "VGS · Diagnose" \
    "$repo/bin/vgshell-tui" present --presentation plain --plugin vgs.agent-debug --dir "$repo/shell/plugins/vgs.agent-debug" -- \
    tui/diagnose.sh claude task acme.needs install pacman "cups, cups-pk-helper, system-config-printer" "$(date +%Y-%m-%dT%H:%M:%S%:z)" "$record"
  terminal_shot "$world" "agent-debug-$mode-unmute" org.vgs.tui "VGS · Unmute a program" \
    "$repo/bin/vgshell-tui" present --presentation full --plugin vgs.agent-debug --dir "$repo/shell/plugins/vgs.agent-debug" -- \
    tui/unmute.sh firefox
  expect "acme.needs turns off after the shots" ok ipc shell setPluginEnabled acme.needs false
  terminal_stand_in
  cp -- "$pkg_real" "$repo/bin/vgshell-pkg.next" && mv -T -- "$repo/bin/vgshell-pkg.next" "$repo/bin/vgshell-pkg"
  expect "firefox is unmuted" ok ipc vgs.agent-debug invoke unmute firefox
  expect "Web Content is unmuted" ok ipc vgs.agent-debug invoke unmute "Web Content"
  agent_debug_unset_agent
  expect_poll "Crash watch reads Off again" Off agent_debug_watch
  rm -f -- "${shim:?}/journalctl" "${shim:?}/claude" "${shim:?}/codex"
  tree_rescan "the Agent Debug stand-ins leave the scan"
}

# local_sync_shot_world WORLD: two fixture jobs in the stand-in user
# manager over WORLD: a script job that watches, and a direct rsync job
# whose last run wrote an rsync error line, each copying a folder of a
# home the images name, never the sandbox's. Neither runs; the plugin
# reads the first one's script as data.
local_sync_shot_world() { # WORLD
  local world="$1" props now watch_exec copy_exec blocks
  local_sync_stand_ins "$world" || return
  props="$(cat -- "$world/props")" || return
  now="$(date +%s)"
  mkdir -p -- "$world/scripts"
  cat >"$world/scripts/photos-backup.sh" <<'EOF'
#!/usr/bin/env bash
SRC="/home/alex/Pictures"
DST="/run/media/backup/Pictures"
while inotifywait -r -e close_write "$SRC"; do
  rsync --archive --delete "$SRC/" "$DST/"
done
EOF
  watch_exec="{ path=$world/scripts/photos-backup.sh ; argv[]=$world/scripts/photos-backup.sh ; ignore_errors=no ; start_time=[n/a] ; stop_time=[n/a] ; pid=0 ; code=(null) ; status=0/0 }"
  copy_exec="{ path=/usr/bin/rsync ; argv[]=/usr/bin/rsync --archive /home/alex/Documents/ /run/media/backup/Documents/ ; ignore_errors=no ; start_time=[n/a] ; stop_time=[n/a] ; pid=0 ; code=(null) ; status=23/n/a }"
  blocks="$(printf '%s\n' "Id=photos-backup.service" "Description=Back up Pictures" "LoadState=loaded" "ActiveState=active" "SubState=running" \
    "Result=success" "Type=simple" "ExecStart=$watch_exec" "TriggeredBy=" "FragmentPath=$home/.config/systemd/user/photos-backup.service" \
    "UnitFileState=enabled" "ExecMainStatus=0" "ExecMainStartTimestamp=@$((now - 7200))" "ExecMainExitTimestamp=")"
  blocks+=$'\n\n'"$(printf '%s\n' "Id=documents-backup.service" "Description=Back up Documents" "LoadState=loaded" "ActiveState=failed" "SubState=failed" \
    "Result=exit-code" "Type=oneshot" "ExecStart=$copy_exec" "TriggeredBy=documents-backup.timer" "FragmentPath=$home/.config/systemd/user/documents-backup.service" \
    "UnitFileState=enabled" "ExecMainStatus=23" "ExecMainStartTimestamp=@$((now - 1500))" "ExecMainExitTimestamp=@$((now - 1490))")"
  device_reply systemctl 0 $'photos-backup.service enabled enabled\ndocuments-backup.service enabled enabled' --user list-unit-files --type=service --no-legend --plain
  device_reply systemctl 0 "$blocks" --user show --timestamp=unix -p "$props" "*.service" photos-backup.service documents-backup.service
  python3 - "$world/journal.jsonl" "$now" <<'PY'
import json, sys
path, now = sys.argv[1], int(sys.argv[2])
lines = [("rsync", 3, now - 1491, 'rsync: [generator] failed to set times on "/run/media/backup/Documents/.": Read-only file system (30)'),
         ("rsync", 3, now - 1490, "rsync error: some files/attrs were not transferred (see previous errors) (code 23) at main.c(1338) [sender=3.4.1]")]
with open(path, "a") as out:
    for comm, priority, at, message in lines:
        out.write(json.dumps({"__REALTIME_TIMESTAMP": str(at * 1000000), "MESSAGE": message, "_COMM": comm,
                              "_SYSTEMD_USER_UNIT": "documents-backup.service", "PRIORITY": str(priority)}) + "\n")
PY
}
local_sync_shot_press() { # LABEL: a click on the flyout's icon button LABEL, found by its label
  local box x y
  box="$(ipc smoke labelledGeometry panel vgs.local-sync IconButton "$1")" || return 1
  [[ $box == \[* ]] || return 1
  read -r x y < <(python3 -c 'import json,sys; x,y,w,h=json.loads(sys.argv[1]); print(int(x+w/2), int(y+h/2))' "$box") || return 1
  hover "$((x + 1))" "$y" || return 1
  click "$x" "$y"
}
local_sync_shot_cards() { ipc smoke readInstance panel vgs.local-sync cards | py_reply 'import json,sys; t=sys.stdin.read().strip(); print(json.dumps(sorted(c["state"] for c in json.loads(t))) if t.startswith("[") else t)'; }
local_sync_shot_shown() { ipc smoke instanceGeometry "$1" "$2" | py_reply 'import sys; print("hidden" if sys.stdin.read().strip() == "absent" else "shown")'; } # HOST ID
local_sync_shot_agent() { # AGENT, or "" for none
  python3 - "$home/.config/vgshell/shell.json" "$1" <<'PY'
import json, os, sys
path, agent = sys.argv[1], sys.argv[2]
data = json.load(open(path))
rows = data.setdefault("plugins", [])
row = next((r for r in rows if isinstance(r, dict) and r.get("id") == "vgs.agent-debug"), None)
if row is None:
    row = {"id": "vgs.agent-debug"}
    rows.append(row)
if agent:
    row["agent"] = agent
else:
    row.pop("agent", None)
json.dump(data, open(path + ".tmp", "w"), indent=2)
os.replace(path + ".tmp", path)
PY
}
local_sync_shot_draft() { ipc vgs.agent-debug invoke draft "" | py_reply 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["facts"] is not None and d["facts"]["unit"], d["agent"]]))'; }
scene_local-sync() { # MODE
  local mode="$1" world="$sandbox/local-sync-shots-$1" saved="$sandbox/local-sync-shots-$1.json" draft
  cp -- "$home/.config/vgshell/shell.json" "$saved"
  expect "Agent Debug is on for its window" ok ipc shell setPluginEnabled vgs.agent-debug true
  expect_poll "Agent Debug is built for its window" True record_exists vgs.agent-debug
  expect "Agent Debug's window opens on its recovery choice" ok ipc shell summon window vgs.agent-debug '{}'
  expect_poll "Agent Debug's window maps" 1 window_count "Agent Debug"
  take "local-sync-$mode-agent-debug-recovery"
  expect "Agent Debug's window closes" ok ipc shell hide window vgs.agent-debug
  expect_poll "Agent Debug's window is gone" 0 window_count "Agent Debug"
  if ships_plugin vgs.local-sync; then
    local_sync_shot_world "$world" || fail "the Local Sync fixture jobs could not be planted"
    printf '#!/bin/sh\nexit 0\n' >"$shim/claude"
    chmod 755 "$shim/claude"
    local_sync_shot_agent claude || fail "choosing Claude Code for Agent Debug failed"
    tree_rescan "Claude Code is found for the Diagnose draft"
    expect "Local Sync is on for its flyout" ok ipc shell setPluginEnabled vgs.local-sync true
    close_notices
    expect "Local Sync places its bar item" ok ipc shell setPluginPlaced vgs.local-sync true
    expect_poll "the bar builds the Local Sync item" '"vgs.local-sync"' ipc smoke readInstance "$(bar_key)" vgs.local-sync moduleName
    click_centre "$(bar_key)" vgs.local-sync || fail "the click on the Local Sync bar item failed"
    expect_poll "the Local Sync flyout opens" shown local_sync_shot_shown panel vgs.local-sync
    expect_poll "the flyout draws the watching and the failed job" '["failed", "watching"]' local_sync_shot_cards
    take "local-sync-$mode-flyout"
    local_sync_shot_press "Job options" || fail "the click on Job options failed"
    point_item popup:panel vgs.local-sync "" "" MenuItem Details >/dev/null || fail "the job menu's Details is not drawn"
    take "local-sync-$mode-menu"
    click_item popup:panel vgs.local-sync "" "" MenuItem Details || fail "the click on Details failed"
    expect_poll "Details shows the failed job" '"documents-backup.service"' ipc smoke readInstance panel vgs.local-sync detailsUnit
    take "local-sync-$mode-details"
    local_sync_shot_press "Back to sync jobs" || fail "the click on Back failed"
    expect_poll "Back returns to the cards" '""' ipc smoke readInstance panel vgs.local-sync detailsUnit
    click_item panel vgs.local-sync RowAction "Send to agent" || fail "the click on Send to agent failed"
    expect_poll "Send to agent opens Agent Debug's draft" 1 window_count "Agent Debug"
    expect_poll "the draft holds the failed job for Claude Code" '["documents-backup.service", "Claude Code"]' local_sync_shot_draft
    take "local-sync-$mode-agent-debug-draft"
    expect "the draft is cancelled" ok ipc vgs.agent-debug invoke draft-cancel ""
    expect "Agent Debug's window closes after the draft" ok ipc shell hide window vgs.agent-debug
    expect_poll "Agent Debug's window is gone after the draft" 0 window_count "Agent Debug"
    local_sync_shot_agent "" || fail "clearing Agent Debug's agent failed"
    expect "the plugin settings are read again" ok ipc shell reloadConfig
    click_centre "$(bar_key)" vgs.local-sync || fail "the second click on the Local Sync bar item failed"
    expect_poll "the Local Sync flyout opens again" shown local_sync_shot_shown panel vgs.local-sync
    click_item panel vgs.local-sync RowAction "Send to agent" || fail "the second click on Send to agent failed"
    expect_poll "Send to agent with no agent opens the draft" 1 window_count "Agent Debug"
    expect_poll "the draft holds the failed job with no agent" '["documents-backup.service", ""]' local_sync_shot_draft
    take "local-sync-$mode-agent-debug-draft-no-agent"
    expect "the agentless draft is cancelled" ok ipc vgs.agent-debug invoke draft-cancel ""
    expect "Agent Debug's window closes after the agentless draft" ok ipc shell hide window vgs.agent-debug
    expect_poll "Agent Debug's window is gone after the agentless draft" 0 window_count "Agent Debug"
    expect "Local Sync leaves the bar" ok ipc shell setPluginPlaced vgs.local-sync false
    expect "Local Sync turns off" ok ipc shell setPluginEnabled vgs.local-sync false
    local_sync_stand_ins_restore "$world"
    rm -f -- "${shim:?}/claude"
  fi
  expect "Agent Debug turns off" ok ipc shell setPluginEnabled vgs.agent-debug false
  user_config_write cat -- "$saved"
  expect "the configuration before the Local Sync images returns" ok ipc shell reloadConfig
  tree_rescan "the Local Sync stand-ins leave the scan"
  park_pointer
}

scene_packages() { # MODE
  local mode="$1" was
  # The harness seed starts vgs.updates disabled, which fades every update
  # option on the page. The planted snapshot keeps the service from running
  # a check while it is on.
  was="$(plugin_enabled vgs.updates)" || { fail "the Packages shots cannot read whether vgs.updates is enabled"; return; }
  updates_snapshot_plant
  expect "enabling vgs.updates for its Packages shots is allowed" ok ipc shell setPluginEnabled vgs.updates true
  expect_poll "the updates service reads the planted snapshot for Packages" 6 updates_pending
  expect "the updates service runs no check for Packages" False updates_checking
  # Turning Updates on raises its tools notice for the sandbox's missing
  # requirements, over the page.
  close_notices
  expect "System Settings opens General Packages" ok ipc shell summon window vgs.system '{"pane":"vgs.packages"}'
  expect_poll "System Settings mounts Packages" '["vgs.packages"]' window_panes
  # Check for updates drops its turn-on hint only while its switch reads on.
  expect_poll "Packages draws Check for updates on" '""' ipc smoke readMatchingDescendant window vgs.system Field label "Check for updates" hint
  expect_poll "no requirement notice covers Packages" 0 layer_count vgs:notice
  park_pointer
  take "packages-$mode-updates"
  ipc smoke revealText window vgs.system Field 'Review command' >/dev/null || { fail "Packages could not reveal Review command"; return; }
  park_pointer
  take "packages-$mode-agent-review"
  expect "System Settings closes after Packages" ok ipc shell hide window vgs.system
  expect_poll "the Packages window is gone" hidden system_shown
  expect "the updates service ran no check for Packages" False updates_checking
  if [[ $was != True ]]; then
    expect "vgs.updates returns to off after Packages" ok ipc shell setPluginEnabled vgs.updates false
    expect_poll "vgs.updates is off after Packages" False plugin_enabled vgs.updates
  fi
}

# The page notices and the carried Callout callers, each in the real page
# with a refused result planted by notice-banners' disposable setup.
notice_banner_read() { # HOST ID TYPE KEY VALUE PROPERTY
  ipc smoke readMatchingDescendant "$@"
}
notice_banner_type() { # FILE OBJECT_NAME OLD_TYPE
  python3 - "$tree/$1" "$2" "$3" <<'PYTYPE'
import re, sys
from pathlib import Path
source = Path(sys.argv[1]).read_text()
print("Callout" if re.search(r'Callout\s*\{\s*objectName:\s*"' + re.escape(sys.argv[2]) + '"', source) else sys.argv[3])
PYTYPE
}
notice_banner_take() { # MODE NAME HOST ID TYPE TEXT
  local mode="$1" name="$2" host="$3" id="$4" type="$5" text="$6"
  expect_poll "the $name message is visible" true notice_banner_read "$host" "$id" "$type" text "$text" visible
  park_pointer
  take "notice-banners-$mode-$name"
}
scene_notice-banners() { # MODE
  local mode="$1" state type=Label
  expect "Plugins opens for its notices" ok ipc shell summon window vgs.settings '{}'
  expect_poll "Plugins maps for its notices" 1 settings_count
  for state in problems refusals list; do
    expect "Plugins plants its $state state" "$state" ipc smoke invokeInstance window vgs.settings bannerShot "$state"
    case $state in
      problems) type=LinkText; tree_has shell/plugins/vgs.settings/PluginPage.qml 'tone: Steps.problemTone([modelData])' && type=Callout
        local problem_text
        problem_text="$(ipc smoke readInstance window vgs.settings bannerShotText | py_reply 'import json,sys; print(json.load(sys.stdin))')" || return 1
        notice_banner_take "$mode" plugin-problem window vgs.settings "$type" "$problem_text" ;;
      refusals) type=Label; tree_has shell/plugins/vgs.settings/PluginPage.qml 'model: page.row === null ? [] : page.panel.headReplies(page.row.id)' && type=Callout
        local refusals=$'Could not save this change. Try again.\nCould not open the tool install notice.\nCould not retry the setup step.'
        [[ $type != Callout ]] || refusals='Could not save this change. Try again.'
        notice_banner_take "$mode" plugin-refusals window vgs.settings "$type" "$refusals" ;;
      list) type=Label; tree_has shell/plugins/vgs.settings/ListPage.qml 'objectName: "plugins-notice"' && type=Callout
        notice_banner_take "$mode" plugin-list window vgs.settings "$type" 'No plugin named Calendar is available.' ;;
    esac
  done
  settings_close
  expect "Voice is off for its setup notice" ok ipc shell setPluginEnabled vgs.voice false
  expect "Plugins opens the disabled Voice setup" ok ipc shell summon window vgs.settings '{"plugin":"vgs.voice","tab":"Setup"}'
  expect_poll "Plugins maps the disabled setup page" 1 settings_count
  page_setup
  expect_poll "the disabled setup notice is visible" true notice_banner_read window vgs.settings Callout title 'Turn on Voice to continue setup' visible
  take "notice-banners-$mode-disabled-setup"
  settings_close
  expect "System opens for its page notice" ok ipc shell summon window vgs.system '{}'
  expect "System plants its page notice" 'That section is not available.' ipc smoke invokeInstance window vgs.system bannerShot 'That section is not available.'
  type=Label; tree_has shell/plugins/vgs.system/Window.qml 'objectName: "system-notice"' && type=Callout
  notice_banner_take "$mode" system window vgs.system "$type" 'That section is not available.'
  expect "System closes its page notice" ok ipc shell hide window vgs.system
  local plugin message
  for plugin in packages network vpn tailscale; do
    expect "$plugin enables for its notice" ok ipc shell setPluginEnabled "vgs.$plugin" true
    close_notices
    expect "System opens $plugin for its notice" ok ipc shell summon window vgs.system "{\"pane\":\"vgs.$plugin\"}"
    expect_poll "System mounts $plugin for its notice" "[\"vgs.$plugin\"]" window_panes
    message='Could not connect. Try again.'
    [[ $plugin != packages ]] || message='Could not save this change. Try again.'
    if [[ $plugin == vpn ]]; then state=problem; else state="$message"; fi
    expect "$plugin plants its refused result" "$state" ipc smoke invokeInstance window "vgs.$plugin" bannerShot "$state"
    type=Label
    case $plugin in
      packages) tree_has shell/plugins/vgs.packages/Pane.qml 'objectName: "packages-problem"' && type=Callout ;;
      network) type="$(notice_banner_type shell/plugins/vgs.network/NetworkBody.qml network-problem LinkText)" || return 1 ;;
      vpn) type="$(notice_banner_type shell/plugins/vgs.vpn/VpnBody.qml vpn-problem Label)" || return 1 ;;
      tailscale) type="$(notice_banner_type shell/plugins/vgs.tailscale/TailscaleBody.qml tailscale-problem Label)" || return 1 ;;
    esac
    notice_banner_take "$mode" "$plugin" window "vgs.$plugin" "$type" "$message"
    if [[ $plugin == vpn ]]; then
      expect "Nord plants its section error" nord-section ipc smoke invokeInstance window vgs.vpn bannerShot nord-section
      ipc smoke revealText window vgs.system RowAction 'Change location' >/dev/null || fail "Nord's location action is not drawn"
      notice_banner_take "$mode" nord-section window vgs.vpn Callout 'Could not load NordVPN locations. Try again.'
      expect "Nord opens its location dialog with the error" nord-dialog ipc smoke invokeInstance window vgs.vpn bannerShot nord-dialog
      expect_poll "Nord's location dialog is visible" true notice_banner_read window vgs.vpn Dialog objectName vpn-nord-picker visible
      park_pointer
      take "notice-banners-$mode-nord-dialog"
    fi
    expect "System closes $plugin after its notice" ok ipc shell hide window vgs.system
  done
  expect "Tailscale opens its exit chooser for its notice" ok ipc shell summon panel vgs.tailscale '{}'
  expect "Tailscale plants the offline exit result" exit ipc smoke invokeInstance panel vgs.tailscale bannerShot exit
  type="$(notice_banner_type shell/plugins/vgs.tailscale/ExitNodes.qml tailscale-exit-problem Label)" || return 1
  notice_banner_take "$mode" tailscale-exit panel vgs.tailscale "$type" 'This exit node is offline.'
  expect "Tailscale closes its exit chooser" ok ipc shell hide panel vgs.tailscale
  expect "Bluetooth enables for its error notice" ok ipc shell setPluginEnabled vgs.bluetooth true
  close_notices
  expect "Bluetooth opens its power error notice" ok ipc shell summon panel vgs.bluetooth '{}'
  expect "Bluetooth plants its refused power result" 'VGS could not turn Bluetooth on.' ipc smoke invokeInstance panel vgs.bluetooth bannerShot 'VGS could not turn Bluetooth on.'
  # The old caller displays its hint ahead of an error. The fixture keeps
  # the error visible in the before image by supplying no competing hint.
  type=Label; tree_has shell/plugins/vgs.bluetooth/Panel.qml 'objectName: "bluetooth-power-problem"' && type=Callout
  notice_banner_take "$mode" bluetooth panel vgs.bluetooth "$type" 'VGS could not turn Bluetooth on.'
  expect "Bluetooth closes its power error notice" ok ipc shell hide panel vgs.bluetooth
  updates_snapshot_plant
  expect "Updates enables for its outcome notice" ok ipc shell setPluginEnabled vgs.updates true
  close_notices
  expect "Updates opens for its outcome notice" ok ipc shell summon window vgs.updates '{}'
  for state in failed stopped; do
    expect "Updates plants its $state result" "$state" ipc smoke invokeInstance window vgs.updates bannerShot "$state"
    if [[ $state == failed ]]; then message='The update run failed. Open the last log for details.'; else message='The update run was stopped.'; fi
    notice_banner_take "$mode" "updates-$state" window vgs.updates Callout "$message"
  done
  expect "Updates closes after its outcome notices" ok ipc shell hide window vgs.updates
  expect "Windows enables for its VGlass notice" ok ipc shell setPluginEnabled vgs.windows true
  close_notices
  expect "System opens Windows for its VGlass notice" ok ipc shell summon window vgs.system '{"pane":"vgs.windows"}'
  expect_poll "System mounts Windows for its VGlass notice" '["vgs.windows"]' window_panes
  ipc smoke revealText window vgs.system Callout 'VGlass could not load. Try rebuilding it.' >/dev/null || fail "the VGlass notice is not drawn"
  notice_banner_take "$mode" windows window vgs.windows Callout 'VGlass could not load. Try rebuilding it.'
  expect "System closes after the VGlass notice" ok ipc shell hide window vgs.system
}

park_pointer
take "00-desktop"

# An inherited trap can see the same subshell failure again in its parent.
# The sandbox marker preserves the first command and source for this run.
# Shell quoting keeps a heredoc in one physical diagnostic line.
set -E
trap 'sandbox_shots_status=$?; if [[ $- == *e* ]]; then if [[ ! -e $sandbox/shots-aborted ]]; then : >"$sandbox/shots-aborted"; printf "sandbox-shots: aborted scene=%s mode=%s command=%q source=%s:%s status=%s\n" "${scene:-setup}" "${mode:-setup}" "$BASH_COMMAND" "${BASH_SOURCE[0]}" "$LINENO" "$sandbox_shots_status" >&2; fi; exit "$sandbox_shots_status"; fi' ERR

shots_scene_loop() {
  for mode in "${mode_list[@]}"; do
    if [[ ${#enable_ids[@]} -gt 0 || ${#disable_ids[@]} -gt 0 ]]; then capture_plugin_states "$mode"; fi
    for scene in "${scenes[@]}"; do
      set_mode "$mode" || { fail "the $scene $mode capture theme could not be set"; continue; }
      scene_desktop "$scene" "$mode" || { fail "the $scene $mode desktop could not be set"; continue; }
      capture_state_record "$scene" "$mode" || continue
      shots_scene_run "scene_$scene" "$mode"
    done
  done
}
# Bash drops the whole top-level command on an expansion error such as
# $(( 1.5 )), with no failed command for the ERR trap to see. eval turns
# that drop into status 1, so the trap names the scene and fails the run.
eval shots_scene_loop

# No scene may authenticate against the host user: harness.sh's sentinels
# log any call, and a logged one fails the run (rows/auth-sentinel.sh).
if [[ -s $auth_log ]]; then fail "a scene reached an authentication sentinel: $(tr '\n' ';' <"$auth_log")"; else ok "no scene reached an authentication sentinel"; fi
echo "sandbox-shots: dir=$SHOT_DIR shots=$(wc -l <"$SHOT_DIR/shots.tsv" 2>/dev/null || echo 0) failures=$failures"
[[ $failures -eq 0 ]] || exit 1
if [[ $unmeasured -ne 0 || ${#not_measured_rows[@]} -gt 0 ]]; then
  printf 'sandbox-shots: status=not-measured scenes=%s rows=%s\n' "$unmeasured" "$(IFS=,; echo "${not_measured_rows[*]}")"
  exit 77
fi
if [[ $baseline_side == before ]]; then
  shots_baseline_io seal "$baseline_ledger" "$self" "" 3>&"$shots_baseline_fd"
  exec {shots_baseline_fd}>&-
fi
