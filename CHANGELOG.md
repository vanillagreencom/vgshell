# Changelog

## Unreleased

- Under AI model in Jarvis Voice settings, Set up local model lists four measured models with their graphics memory and test results. Choose a model that fits and see its download size before you agree. It asks before downloading, shows progress and tests the model on your computer. If it passes, Jarvis Voice uses it. You can keep your previous choice as the first backup or leave out cloud backups. Remove lets you choose one model and shows how much disk space you got back.

- The settings, panels, messages, terminal windows and Jarvis speak in plain words. Explanations that only repeated their setting are gone. Terminal questions about a plugin, a reset or a repair now say what is lost and if it can be undone.

- When Jarvis asks for a yes, the line of Always allow now always shows who receives the content, and the card of a command says if it can use the internet and your local network. The question before Jarvis replaces a note shows the new text.

- Dev Tools lists a missing program under a name that you can read, with the name of the plugin that needs it.

- When two-way sync stops at the deletion limit, the Google Drive flyout can show how many files would be removed from each side and a sample of their names. Select Allow once to review the full list by folder in the terminal. Keep both folders unchanged on every computer until sync finishes. The usual limit applies to every repeat.

- Every list in Settings works in one way: a cross in the entry removes it after a question, and the last row adds one. An entry with several fields opens in place. For plugins, use `EntryList` in place of `RowAction` with `removesItem`, which is gone. A `list` setting takes `noun`, what one entry is called, and `summary`, the fields that a closed entry shows.

- Bluetooth shows the listening mode of connected AirPods Pro 3 and AirPods Max with a Lightning port under My devices, in the flyout and in System Settings, and changes it: Noise cancellation, Transparency, Adaptive on AirPods Pro 3, or Off. When the AirPods refuse a mode, the control goes back to the mode they use. AirPods Pro 3 also show the battery of the left one, the right one and the case, each while it reports. VGS talks to the AirPods only while Bluetooth is open, and does not call them back when they leave.

- `qs.Ui` adds `PasswordField`, the one field for a secret. `TextField` no longer has `password`: use `PasswordField`, with `clear()` and `insert()` in place of setting `text`.

- The Power flyout on a laptop shows the battery's health, a chart of its level over the last 24 hours, and how long the last sleep on battery was and how much of the battery it used. Point at an hour of the chart, or use the arrow keys, to read its level.

- Jarvis now asks a model in Ollama to answer without thinking first, so you hear the first word sooner. If you already use Ollama with Jarvis, its answers can be shorter or less thorough than before. Jarvis has no setting for this.

- Jarvis Voice can do work inside an application's window for you, such as answering a mail or filling in a form. Skydive, an OpenAI model, sees the display you are on and clicks and types there. Jarvis asks once before each task and says what came of it. It can't tell if Skydive types in a password field, and the card says so. Stop, the lock screen and the end of the conversation end it at once. OpenAI sees a window from Private windows as a black area. Install it with Set up Skydive on the Jarvis page in Settings, where the Skydive setting turns it off.

- Locking the screen, pressing Talk, changing a Jarvis setting or a failure of the AI model now also stops whatever Jarvis Voice is still doing, if it can be stopped. Before, a search or a command went on until it was done.

- When you do not answer a permission card in time, Jarvis Voice now says that nothing was started. Before, it could say that the tool had timed out.

- Printers does everything in VGS and no longer opens a separate Print Settings program. An empty list reads "No printers added" with Add printer, where it used to show an error, and Printers shows Setup needed only when printing is not installed or is off. Each printer shows whether it is ready, printing, paused, stopped or offline, and has a page with its waiting jobs, Cancel job, Paper size, Two-sided, Color and Quality. Add printer searches your network with no password and lists a printer that needs its maker's driver as one VGS cannot add. Remove asks first, and a change asks for your password once.

- Bluetooth searches for classic and Low Energy devices in turn while Nearby is open. Earbuds that advertise a separate Fast Pair entry can now show one row with Pair on the classic device.

- A Bluetooth device's icon shows its state: bright on a round ground while the device is connected, and grey otherwise. Its battery level stands at the right of its row, and the lines Connected, Not connected and Not paired are gone; pointing at a device shows its state in words. A click on a device still connects or disconnects it, and its row draws no word for that. A trusted device that never paired offers Pair. Connecting… and Disconnecting… show beside the device while they last. A right click opens a device's menu, there and in the other device lists, such as Wi-Fi networks, printers and Tailscale devices.

- A finger tap now works on bar icons, icon buttons and other controls that show a tooltip. Before, the tooltip took the tap and the control did nothing.

- The second of two quick clicks on a row in a device list, such as Bluetooth devices, printers and Tailscale devices, now counts. Before, a click right after another one did nothing, for example when you disconnected a device and clicked it again at once.

- The Jarvis console opens tiled beside your other apps. You can still float it with Hyprland's window controls.

- Tray icons in the bar take one colour, so they match your other bar icons. Plugins > Tray > Icon tint is Theme by default, the colour of the other bar icons, and follows theme changes. Custom uses a colour you pick, and Off keeps each app's own colours. A full-colour icon keeps its shape and inner detail in the tint. Settings has a colour picker for colour settings: a hue and shade area, a hue strip, a hex code field and a preview of the old and new colour, and the colour changes only when you press Done.

- Jarvis's Setup tab lists every provider key under Providers and keys, each with its name, its provider where the name does not say it, the features that use it and its status: Not checked yet, Working (checked on its date), Check failed with the reason, or Check unavailable for this provider. Each key has Edit, Check and Remove, and Check and Remove ask first. Add API key opens a form on the same page with Provider, Key name and a masked API key field, and no terminal; only its Open key page link opens the browser. Choosing a cloud voice with no key continues into that form, and Cancel keeps the voice you had. Apps and local models lists the signed-in apps and local servers apart from the keys, with Find apps and local models. On Settings, Voice provider is Provider, Voice key is API key, and the AI model's Account is Provider and key, and a key reads by its name alone.

- Jarvis starts the pause before you can confirm a request only when Hyprland reports that your screen showed that request, not when the frame is only queued. If VGS cannot get that report, the request says that you cannot confirm it, and Cancel still works. This needs the VGS 5 engine, `vgshell-quickshell`, which every install channel now requires.

- With no display layout saved in Settings, the login screen draws each display with the mode, position, scale and rotation your last session used, and a saved layout still takes precedence. With the primary display set to Automatic, the login form goes on the display with the most pixels.

- The Jarvis console reads as one chat app. Its header shows the title Jarvis, one status chip, New conversation, More and Settings on every tab, and the first tab is Chat. The message box starts at one line, grows with your text and holds the model and effort choices and a round Send; while Jarvis works, Stop takes Send's place. A change of model or effort asks first, since it starts a new conversation. Under a voice that takes speech only, the message box is locked under one notice that says how to talk, with a Voice settings link. Your turns stand on a light fill, Jarvis's answers run across the window, and no row shows a time. Needs you lists each ask as a card, with Show snoozed beside the count, and an action Jarvis could not confirm shows one notice with Retry. Message limits, History limits and Stop moved into More, which also opens Jarvis home. The Corner radius of the Windows settings now also rounds cards, at three quarters of its value, and a set control radius also rounds the console's round Send and Stop.

- In every theme, the tmux session label takes the active pane border's colour: the readable terminal palette colour nearest in hue to the theme's main colour, which the bar's active desk draws. With the VGS theme, the session label and the active border are the terminal's red, inactive windows and right-side status are grey, and the current window is blue. tmux draws these from your terminal's own palette, so a session over SSH shows them too. With any theme, grey muted text in tmux stays grey wherever the terminal palette has a readable grey that is dimmer than the text and apart from it, instead of taking a nearby colour.

- When an app asks to share your screen, VGS's own picker opens, with no setup step. VGS sets it up when Capture starts, keeps every other line of your screen sharing settings, and waits while an app shares your screen, since setup restarts screen sharing. Turning Capture off gives screen sharing its own picker back once no app shares your screen, and a notification says so when it cannot. The picker's preview stays in place while its list scrolls, and the row you select scrolls into view under it.

- Agent Debug is a new plugin. When one of your programs crashes or a VGS setup task fails, it shows a notification with Diagnose, which opens the agent you choose, Claude Code, Codex, Copilot, Pi or OpenCode, in a floating terminal with the facts of the failure and a read-only diagnose skill. It notifies at most once a minute per program or task, only after you choose an agent, and a crash notification offers Mute, which the Settings tab's Muted programs list undoes.

## 0.1.4 (2026-11-03)

- VGS requires Hyprland 0.57. On 0.57, Capture finds windows to select, Jarvis reads the screen and the desktop, a press on another monitor closes the launcher, and a scratchpad opens on the monitor its Screen setting names. The launcher keeps the keyboard while it is open.

- Jarvis Talk is Super with the physical J key, and privacy Mute adds Shift, because Hyprland 0.57 no longer matches the Right Alt shortcuts. Saved Talk and Mute bindings on the old Right Alt defaults move to the new keys automatically.

- Power has a power menu on a key you choose in its Settings. It lists Log out, Suspend, Hibernate, Reboot, Shut down and Switch user. Holding Space, Enter or the pointer on a row for 2 seconds fills it and runs that action; releasing early or pressing Escape runs nothing. The card is as wide as its rows.

- Log out in the launcher's System menu ends the graphical session and returns to the login screen. Every System menu action and the power menu take the same path, and a refused action shows its failure.

- Power shows whether the compositor configuration lets a key press and pointer movement wake the displays before you rely on display off, and says when that configuration cannot be read.

- The screensaver draws on pure black on every theme, with theme colours kept readable against it. When idle locking starts, the running screensaver stays over the lock; the first movement, click or key reveals Lock without typing into its password field.

- Lock has a Temporary unlock setting, off by default. While it is on, an application running as you, such as Jarvis, can unlock the desktop without a password for up to 60 seconds and lock it again without restarting VGS. The Details tab shows whether temporary access is off, allowed or active, and turning the setting off locks the desktop at once.

- While a screen recording runs, the bar shows a recording icon that stops the recording on click, even when the capture widget is not in the bar. A finished recording's notification offers Show, which opens its folder in your file browser.

- Area screenshots reach the clipboard as soon as each capture finishes, and no capture helper keeps running afterwards. On a rotated monitor, area selection shows each monitor upright and unstretched, and the saved and copied image is the region you picked.

- Automations that need the internet wait for a connection instead of failing offline. A new automation has Needs internet on. After a wake or a login the network gets a grace period, a waiting automation runs once when the connection returns, and a run stopped only by a missing network or name lookup is recorded as skipped, not failed.

- A failed automation's notification shows the output line that names the cause, not the output's last line, and offers Open log to read the run in your editor. Automation notifications show the Automations icon with a small success or failure badge on its corner.

- Updating VGS no longer restarts PipeWire, so a call keeps its microphone and speakers. Muted notification sounds stay muted when their sound rule lifts and returns.

- Every route that installs from pacman or the AUR offers the same agent review before it asks for your password or builds, including first installs, requirement installs and plugin setup, with Updates absent or turned off. System Settings has a Packages page under General for updates and agent review, and the Updates window and the launcher open it instead of a terminal editor.

- VGS's own packages never ask for review, and a saved Install without review installs without asking. An AUR build that fails only in the package's own tests, on paru 2.1 or 2.2, offers one Retry without tests and explains the trade. An update step whose package origin cannot be read stops instead of running on an incomplete review.

- Tailscale accounts sit in their own card, with icon buttons to add an account and sign out. Add account adds the account or returns to the previous one, a signed-out account offers Sign in, and the login operator step stays done across account changes. After Allow on a fresh install, the card shows the saved accounts at once.

- Each Tailscale device row has a Copy icon. A device that accepts ssh also has Connect in terminal, which opens your terminal on an ssh session to that device, in a window of a shared tailnet tmux session when tmux is installed.

- AI Usage cards show the 5-hour bar only for an account that has a 5-hour window, and show API credits and Cloud credits wherever the provider reports them, in regular and compact cards.

- The Jarvis Console has Now, Needs you and History views. Needs you lists what waits on you, with Reply, Done and Later. History groups conversations by session and day with search, and lists tasks and problems as plain sentences with their cause.

- When the saved Jarvis model is refused, Jarvis answers with the preferred or default model, shows one notice naming both, and keeps your saved setting. Jarvis voice recognition uses the words in your dictation replacements, so names such as your machines' are heard correctly. A voice conversation writes one audit row when it starts and one when it ends.

- A saved background draws after an update and restart, including one saved from another theme, and every background change reaches the running shell. A missing or unreadable saved image falls back to the theme's image instead of a black desktop.

- The tmux bar uses the attached terminal's own palette, locally and over ssh.

- Only one list row shows a hover at a time, including when the pointer moves into expanded content or a nested list. Long flyout lists, such as the network list, open at the top. A menu reopened from the keyboard after you chose an entry highlights an entry again, so Return works at once.

- Key hints under dialog and card buttons are smaller and muted, with no outline, a translucent fill and space between them and the buttons. Floating setup terminals leave exactly one blank row between steps.

- Themes reads its theme list, backgrounds and catalog only while a theme browser is open, instead of every minute, and keeps noticing theme folder changes with many themes installed. Jarvis's audio supervisor no longer wakes 20 times a second while idle.

- VGS requires the VGS Quickshell engine release in which every child process the shell starts, including version checks, ends with the shell. The per-child guards that 0.1.3 kept are removed.

- The Nix install runs on NixOS only. On another system the flake and the NixOS curl install stop before the shell starts and name the package or curl install for that system.

## 0.1.3 (2026-10-23)

- Power has a section in System Settings with the idle timeline, battery alerts and power profiles. Each idle step shows its time and opens the setting that controls it. Battery-only fields stay hidden on desktops, and a missing power profiles service offers installation.

- Power can turn every display off after the chosen idle interval and sooner while the screen is locked. Keyboard or pointer input turns the displays on again, including after system sleep. The screensaver follows the shared idle order and stops while the displays are dark.

- Power can suspend, hibernate or suspend then hibernate after the chosen idle interval. The default is Never. Unsupported saved methods remain visible so you can choose a supported method; a refused request does not silently choose another method.

- The launcher's System > Sleep menu offers only the Sleep and Hibernate actions available on this computer. Sleep uses suspend regardless of the saved idle choice, and a refused request shows a plain failure message.

- Power offers idle hard disk sleep with an explicit Allow step and the tools it needs. Its System Settings row keeps the current state and action together, and waits for the probe and any missing tool before offering a system change.

- Power can restrict USB device wake and set Wake on LAN for managed wired connections. Wake on LAN changes only after you choose it, retains the chosen value across restarts and applies it to later connections. A failed write appears beside the switch in both Power views with a way to retry.

- Tailscale and VPN have separate plugins, bar icons, flyouts and System Settings sections. Existing settings and enabled states move to the new plugins before they start, including the configuration inherited by a bundled plugin split.

- Tailscale shows the connection, account, this device and network devices in its flyout and System Settings. You can switch accounts, sign in, copy addresses or DNS names and choose an exit node, including recommended nodes and Mullvad locations. The exit-node list supports search and keeps offline nodes unavailable.

- VPN lists saved NetworkManager VPN and WireGuard profiles with connection state, details and confirmed removal. It imports WireGuard and OpenVPN files, offers missing OpenVPN support, and opens NetworkManager's editor to add or edit profiles. Supported password prompts send the password for that connection without keeping a VGS copy. Editing or removing a profile clears its stale failure, and a prompt stays attached to the profile it opened for.

- Automations can schedule in local time or UTC without changing the timezone of later local schedules. A scheduled run waits briefly for NetworkManager to report the network online after a wake, and a failed network read keeps its cause.

- Google Drive review rows open their files from the file name and can dismiss rows that need no action. File actions use the file's type, refuse launchable files and distinguish a file that is gone from one that cannot be read. A failed open leaves the notice visible with its cause.

- Screenshot notifications keep Open and Edit after either action, so the same image can be opened or edited again. File actions that fail keep their notification and explain why, and a callback from a closed plugin no longer acts on its replacement.

- Notification icons stand on the middle of the card, on cards of one body line and of several, and a symbol icon, such as an automation failure or the passwordless sudo lock, draws at the size of an application icon. Before, symbol icons were smaller, and icons sat at the top of a card with several lines.

- Notifications has a configurable Mark read shortcut. Mark all read closes the popups as well as the inbox.

- Muted notification sounds stay muted when an application pauses and resumes a stream or reuses it for a later chime. Held sounds use a private sink, release it when the held stream ends and observe a replaced sound rule without losing the mute.

- Jarvis has its own J bar icon; clicking it opens the Console, while its menu and Mute key control mute. Tap or hold Talk starts listening, a second tap or the end of speech sends it, and Talk interrupts a spoken reply. The tooltip names the account, voice and next action, and the Console keeps keyboard focus on its visible composer.

- Jarvis lists Local separately from cloud voice providers and removes the Auto choice. Voice setup follows the selected provider, offers the matching cloud key and selects a sole stored key. Choosing a local model starts its download; setup checks space, the download and a test clip before reporting Ready. Microphone checks survive a voice change and reset when the microphone changes. Voice failures keep their cause, each Realtime reply gets its own context, and Stop can dismiss audio retries or end a start that cannot complete.

- Jarvis keeps required and optional setup steps separate. API keys, Account search, Personality, Browser, Desktop input, Cloned voice, Agent fleet and the Jarvis session are optional. Cloud key and cloned-voice setup stay on the page that owns them. Cloned-voice setup requires the use and permission confirmations before downloading or recording.

- The Jarvis session step reports its account and start state, offers Retry or Repair for the cause it found, and explains when a home folder does not offer a session. Local voice setup and session tasks read their live terminal state from launch, so a late listing no longer holds their completion. Console status and file lines fit the pane, and preview voices use the selected voice.

- Updates asks before a package review and identifies git updates. It offers a VGS restart notice when needed, reports AUR transport failures and failed probes, and explains a skipped rebuild. Declining or failing the AUR transaction does not offer the VGS package again. A successful update handoff closes the Updates window.

- Plugin Setup pages keep setup steps and optional tools on Setup, explain why a step is unavailable and offer Review on the step whose tool is missing. A turned-off plugin shows one Turn on notice. Hints explain the setting instead of repeating its name, and page links take you to the setup that owns the action.

- Plugin Settings tabs stay pinned, legible and keyboard reachable while the page scrolls. Their cover matches the window background, hides content above the tabs and keeps the surrounding edges and tab rules aligned. Tabs no longer draw a pressed fill.

- Secret and key editors stay on the Settings value row, retain action focus while their presence changes and release saved focus when you leave the page. Sentences under key lists and group rows follow the text spacing of other fields.

- Floating setup terminals derive their minimum size from their content, including the current Updates plan. Long paths wrap after a slash instead of splitting a file name.

- tmux uses theme roles for its session label, status text, current window, menus and client colours. The selected status colours match the theme previews, including the active session and right-hand status text.

- Each Slack workspace row opens its own app setup guide, explains the Slack setup steps and waits for a running guide before offering it again. Browser handoffs stay quiet. Missing key tools link to their Setup step, and the AI Gateway key hint belongs to its own field.

- Dragging a bar widget off the bar keeps its image under the pointer and asks about removal at the original slot. The drag retains its pointer grab until the question owns the keyboard and counts movement only from the focused window.

- List hover stays under the pointer when rows rebuild, including Settings, the clipboard, Automations and the Jarvis Console. Keyboard selection and a later pointer crossing keep their own current row.

- Links in running text are underlined at rest, and link icons align to their visible glyphs. Plugin information can contain line breaks. Message and action spacing follows the text's ink instead of leaving an extra device row beneath descenders.

- Closing a menu restores keyboard input to its window.

- Choosing Custom starts an empty editable draft from the current preset without overwriting an existing draft. Settings switches keep the page at the pressed row instead of scrolling it when the value changes.

- Long dropdown values and menu entries wrap at spaces, keep hyphenated words together and use the font's line height. Their action buttons align with the first line of text, including values drawn at another scale.

- The VGS Quickshell engine owns managed child processes and their descendants through shell exit and crash restart, with corrected query and printer-watch cancellation. Curl installs on Debian forky use the signed amd64 engine asset, and curl installs on NixOS use the flake's patched engine. Self-update and repair prepare the verified engine before switching trees, retain the needed Nix roots and stop on cancellation or a failed identity check. Existing direct-child guards remain in this release.

- Dictation uses a bounded PipeWire audio route with the installed supervisor and records setup failures in diagnostics. Package-manager questions stay on the setup terminal, including when a caller captures its output.

- Clipboard image paste sends Ctrl+V in a terminal for Claude Code, Pi, Copilot CLI and Codex CLI. Terminal text paste keeps Ctrl+Shift+V.

- A running setup terminal is reported as running immediately after launch. A failed wait read keeps that live state instead of replacing it with an empty listing.

- The Plugins search field is unboxed, with its search icon aligned to the heading and the shared gap before hint and typed text. Editing, filtering, focus and keyboard navigation keep using the same field.

## 0.1.2 (2026-10-19)

- The shortcut editor shows how long key listening has left, keeps its actions in place and can reset a shortcut from any editor state. Unsaved changes offer Discard and Save, and the focused setting stays visible when the save bar appears.
- VGS windows open with their top at 20 % of the display height and grow down to a 60 % height cap. Long pages scroll inside the cap, and changing tabs keeps the window's top in place.
- Automations can repeat every chosen number of minutes or hours. History builds only the visible rows and keeps existing rows when a run arrives, so a long history no longer freezes the window.
- Repeated failed automation runs keep one failure notification. After a shell restart or a new login, a run cannot replace another application's notification.
- The Arch curl installer can install the VGS Quickshell engine when it is missing.
- Zed receives copied theme files in the directory it watches, so theme changes reach the editor.
- In the folder list that Browse opens, such as for an automation's Working directory, the folder that Enter opens is marked, and the mark moves with Up and Down. When the pointer leaves the list, the mark goes back to that folder. Before, Up and Down moved to a folder that showed no mark.
- The key hints in the clipboard history, the Jarvis confirmation card and VGS Components show their words as plain theme text beside the key chips. Before, each word sat in a box with a halo that matched no theme.
- VS Code, VSCodium and Cursor use the VGS palette for native editor guides, highlights, controls, badges, debugging and workbench colours that previously kept application defaults.

## 0.1.1 (2026-10-18)

- Each card in the AI Usage panel shows the 5-hour limit last, under the weekly limits. When the weekly limit is at 100 %, the card shows only the weekly limit. When Claude turns away a usage read, the card keeps the last figures and shows no note. A card with no figures yet reads Usage could not be read yet. Before, the 5-hour limit came first, and a turned-away read showed a note that Claude limits how often usage can be read.
- The Agent Warden samples in VGS Components say what Agent Warden shows, in the words of its own Settings page. Before, their info buttons and the Warden dialog named vsys and agent lanes.
- A theme reaches tmux when your tmux configuration is `~/.tmux.conf`, and its session label stays readable over your own status line. VGS now puts its line at the end of your tmux configuration, through a link to a dotfiles folder too, and the theme sets every tmux colour: the status line, menus, pop-ups, copy mode and pane borders. The theme's status-left, the session name, and tmux's own status-right replace yours with their colours. The session name takes the colours of the active desk in the bar. Before, VGS skipped tmux unless `~/.config/tmux/tmux.conf` existed, and a status-left you set after the line VGS added kept its own colours, such as black on blue under Flexoki Light.
- Cloud Sync is now Google Drive, in Settings, the bar, its window, the keyring and its hourly sync. Folder pairs, pause, kept copies, client keys, the Google sign-in and the hourly sync carry over at the first start, with no step from you. For an enabled plugin, a move that meets a running sync waits for it to end. Meanwhile the Google Drive sync row on its Settings page reads Waiting and says that a sync under the earlier name, Cloud Sync, is finishing. When the move cannot go on for another reason, the row says what VGS could not do. The row shows the sync status once the move is done. If you had turned Cloud Sync off, VGS runs the move at shell start. It stops the earlier sync and keeps hourly sync off. An incomplete move retries at the next shell start.
- The Printing step on the Printers page's Setup tab says why printing does not work and what you can do. Without CUPS it reads To do and links Install printing on the Details tab, whose Tools section installs it. When an administrator turned printing off, or VGS could not check printing or read your printers, the step reads Not available and says what will change that. Before, these states read To do with nothing to press.
- On the Setup tab of the Voice page, without the dictation tool, the Setup step reads Not installed and offers Review to install it. Its lines say in plain words what to do, such as Select Set up to start dictation. Before, it read Dictation tool missing with nothing to press, and the lines for a speech engine the tool cannot use and for dictation that is not running named voxtype and the engine build.
- On the Polkit page under Setup, the Password prompts step offers Review when Polkit is not installed, and Polkit is a required tool of the Tools step. When VGS could not check for another password app, or prompts do not work with no other app in the way, the step reads Not available and says what to try: turn Polkit off and on, then restart the computer if prompts still do not work. Before, these states read To do with nothing to press.
- With keyboard focus on an action beside a setting's line, such as Use theme value in Settings > Appearance > Windows, the focus ring starts just above the action's words and stays clear of the slider or switch above it. Before, the ring crossed the bottom of that control, such as a slider's reading.
- A setting's line under its control, such as Set by theme in Settings > Appearance > Motion, Windows and UI, stands the same small gap under a switch, a slider and a choice of buttons. Before, it stood 16 px under a switch, 17 under a slider and 8 under a choice of buttons.
- With no home folder chosen, the Home section of the Jarvis page's Details tab says so once, on Personality. Conversation start text and Jarvis session link Home folder, which opens the field. Before, three rows said that no home folder was chosen, and Jarvis session linked a Settings path that wrapped onto a second line.
- The Details tab of the Jarvis page shows Claude Code, Codex and voxtype once, under Tools. Before, Claude Code and Codex also showed under AI model, and voxtype under Voice read Not installed where Tools read Optional. Cloned voice and Personality now state what they need and link the setting: Voice provider, Local voice model or Home folder.
- VGS reads Hyprland's devices, options and keys only while a plugin part that uses them runs, such as the Keyboard or Mouse service or an open Windows section in System. Before, the Windows service and the Displays plugin kept these reads running for the whole session, though neither uses them. A plugin manifest may give a capability to only some of its kinds with `capabilityKinds`, such as `{ "hyprland": ["pane"] }`. A manifest's `hyprland.options` no longer needs capability `hyprland`, which a plugin names only to read Hyprland's values back.
- The Details tab of the Jarvis page shows Conversation start text under Home: about how many tokens each home file and the whole start text add to every conversation. The count is an estimate from the size of each text, and a file over its budget reads over its budget. Its info button says why each file has a budget.
- The Details tab of the Jarvis page puts each reading in the section of its feature: AI model, Voice, Local voice, Home and Access. The Sign in row and the Setup summary row are gone: the AI model step under Setup keeps Sign in, and the Setup tab's warning mark shows unfinished setup. The Local voice reading offers no setup of its own; Set up local voice is on the Voice step under Setup. Copilot Memory reads Kept by GitHub, and ElevenLabs voices reads No key chosen or Key not stored. Before, both read Your step.
- Jarvis reads `AGENTS.md`, `memory/MEMORY.md`, the persona and the skill list whole whatever their size, and keeps answering. On the Jarvis page under Setup, the Home folder step reads Done and names each file over its size budget, and the Personality row shows its section with a line that says `AGENTS.md` is over its budget. Before, a file over its budget stopped Jarvis until you shortened it. A skills folder with more than 256 entries still stops Jarvis.
- A new Pinned icons or Hidden icons item in Settings > Tray reads Choose an app and pins or hides nothing until you choose an app. Before, it stood for the first running app the list offered, which changed as apps started and stopped. An item you saved without choosing an app now pins or hides nothing; choose its app again.
- The VGlass info button under Settings > Launcher and Settings > Notifications says what the switch does, and links VGlass in Appearance > Windows: the switch works only while that setting is Each surface decides. Before, it said only that the switch could have no effect.
- The info buttons of six Jarvis settings say what the setting is and what you do with it: Home folder, Start Jarvis at boot, Shell tools, Personality, ElevenLabs voices and the Voice step under Setup. Before, they described what Jarvis does inside, such as which files it changes in the home folder.
- A detail row in the Agents panel shows no pointing hand, since a click on it does nothing. A plugin row that takes no click can say so with `clickable: false`: it then draws no hover or press and shows no pointing hand, while an action at its end, such as Remove, keeps its own hover, pointer, focus and click.
- A locked Hyprland window group shows the same border and tab colours as an unlocked one. Before, a locked group's border and active tab switched to the theme's warning colour.
- The notice that offers missing packages counts only the packages it shows as needed, Missing or Outdated: a missing optional package reads Optional in the information colour and is not in the title's count, such as voxtype in the Jarvis notice. After an install that leaves an optional package missing, the notice says it is optional and was not installed, not that it is still missing. A package a later step offers is named once, under its own name with its package manager. Before, the notice named it a second time in its message. The voxtype line under Jarvis now reads Turns what you say into text for the local voice.
- A floating terminal that opens with the VGS logo leaves one blank row between the logo and its first box, such as Remove recording and Set up local voice. Before, it left two.
- Set up screen sharing accepts a link on the way to your Hyprland config folder that leads to a folder only the system can write, such as /home on Fedora Atomic. When setup cannot use the folder, it says why in one sentence that names the folder once, and says what you can do: replace it with a folder you own. Before, setup refused a link to any folder the system owns, and showed its refusal with an internal prefix at the window's left edge.
- Words that name a page of Plugins can be a link that opens the page. The question before a bar item is hidden links the page that shows it again. A plugin writes such a link in a hint as `[words](page:<plugin id>)`, and the plugin check refuses a page named in plain words.
- A setting's name in Settings never ends in "…": a long name wraps onto a second line. Capture's Trim and level finished recordings is now Clean up recordings, and Click to select a window or display and Constant frame rate explain themselves when you point at them or reach them with Tab. A plugin's setting may declare `tooltip`, one short sentence shown that way, and a plugin whose setting name does not fit two lines of the Settings name column is refused.
- An open choice list covers the field under it. Before, the edge of the next field could show just under the list's bottom edge as a second line, such as Camera under the open Video codec list in Settings > Capture.
- Jarvis can speak its replies in your ElevenLabs voices. Choose ElevenLabs under Settings > Jarvis > Voice provider and store an ElevenLabs key with Add key, which now offers ElevenLabs. Voice lists the voices of your ElevenLabs account, the voices you designed or cloned on ElevenLabs's site first, with Preview, which asks first because it uses your key. The local voice still hears you, so Always talk mode works with ElevenLabs, and only the reply text Jarvis lets out goes to ElevenLabs. Talk interrupts the reply, and the AI model hears what you heard of it. Auto never chooses ElevenLabs. The ElevenLabs voices row under Voice links the page where you make a key.
- On the Jarvis page under Setup, each setup button shows once: Set up local voice, Set up browser and Check input. Before, each also showed on a second row, which read Optional beside a row that read the same step as needed. Browser and Desktop input show their own state in the information colour, as optional steps, so they no longer mark Jarvis Setup needed. Local voice is a required step while it is the voice provider, and the Voice step then offers Set up local voice; under a cloud voice Local voice is optional and offers its own setup.
- On the Setup tab, VPN, Login screen, Traffic, Themes and Automations colour each step as the other plugins do: the warning colour only for a step you still need to take, and the information colour for an optional step or for a state you cannot change there, which says why. Traffic capture, Browser theming and While logged out are optional, so they no longer mark their plugin Setup needed in the Plugins list. Before, these plugins drew some optional or unchangeable states in the warning or danger colour, and listed them first on Setup. The VPN and Login screen steps now show a short state, such as Off or Unavailable, and the line under it says why and what you can do.
- Every choice in Settings reads as words. Before, a choice of more than three options showed the value its settings file stores, such as very_high for Recording quality, h264 for Video codec and top-left for the Notifications position. Saved settings keep their values.
- Jarvis has a second cloud voice, Gemini Live from Google. Choose Gemini Live under Settings > Jarvis > Voice provider and store a Gemini key with Add key: Google hears you and speaks the reply, and the AI model you chose still answers. Voice offers Gemini's 30 voices, with Preview. The Realtime key setting is now Voice key, and offers the keys of the chosen cloud voice. Always talk mode still needs the local voice.
- The Jarvis bar tooltip, its Mute not saved notice and its stopped notice after a failed start say what happened and what to do. Before, each also showed an internal code, such as jarvis: hello=timeout. The Jarvis memory row no longer starts with jarvis: memory=sqlite. The code stays in the log and on the Daemon row.
- Settings > Jarvis > Voice provider shows one line of help. Its info button explains Realtime and Auto.
- On the Jarvis page under Setup, the Voice step reads Timed out with what to do when local voice does not get ready in time, and the Setup row after a failed start shows what happened and what to do. Before, each also showed an internal code, such as SPEECH=LOCAL-READY-TIMEOUT or JARVIS: HELLO=TIMEOUT. The code stays in the log and on the Daemon row.
- Jarvis uses the local voice by default: speech stays on your computer and replies start sooner. Realtime stays a choice under Settings > Jarvis > Voice provider, as the slower cloud voice, and Auto keeps its meaning. A Voice provider you already chose stays. Before, the default was Auto, which used Realtime whenever an OpenAI key was stored.
- Agent Warden, AI Usage, Passwordless sudo and Jarvis draw their bar icon in the theme's own colour for each state, as Updates and Cloud Sync do: a warning is one amber on every widget. Before, these four drew a paler or darker shade of that colour.
- In the notifications panel's header, Sound off shows its icon in a round accent box, as Do Not Disturb on and an open History do. Before, Sound off changed only its icon, and the box was square inside the round header. A screen reader names each icon's state: Notification sound on or off, Do Not Disturb on or off, History open or closed.
- Jarvis calls the session that runs your agent fleet your Jarvis session: in the confirmation before a fleet request, the Agent fleet row under Setup, its setup window and the Jarvis README. Before, it called it the master session.
- A button that offers to install a missing command shows the install notice on every press. Before, a press within 10 minutes of Not now showed nothing, in Agent Warden, Bluetooth, Sound, Network, Capture, Clipboard and VPN. VPN's Import WireGuard opens the import once the install ends. A plugin raises an offer with no press through `shell.requirements.suggest`, which still waits 10 minutes after Not now.
- On a small screen such as 1366x768, a floating terminal window, such as btop from System Monitor's See all, shows its whole border. Before, its top edge lay under the bar and its bottom edge past the screen.
- A click on the Voice mic in the bar starts dictation, and a second click stops it, as the dictation key does. Without voxtype, a click offers to install it, then opens Set up. Before, a click opened voxtype's Configure screen. Configure is now Voxtype Settings in the mic's right-click menu.
- The Jarvis page has two new settings under AI model: Model and Effort. They list the models of the app you chose as the AI model, read from that app while the page is open: Claude Code, Codex, GitHub Copilot or Pi. Effort lists the levels a Claude Code, Codex or Pi model takes; GitHub Copilot sets its own. When you choose an app, Jarvis saves Fable 5.1 at high effort where the app offers it, else Opus 5.5 at high effort, else the app's own model and effort. Your choice is saved and reaches the app. A Pi setup is one AI model choice, with its models under Model. For a Pi setup, Jarvis saves Pi's own model and that model's own effort. An Anthropic API key shows both, with Opus 5.5 at high effort by default; other API keys and a local server show neither setting.
- Jarvis with an Anthropic API key runs Claude Opus 5.5 at high effort. Before, it ran Claude Haiku 4.5.
- A plugin's `optionsFrom` setting may declare `hideEmpty: true`: the Settings page then draws no field while nothing is offered for it.
- A plugin can read `shell.status.viewed`: it is true while the Settings window shows that plugin's page.
- Jarvis's Voice provider has a new first choice, Auto, which is the default: Realtime when an OpenAI key is stored, else Local. Storing or removing the key changes the voice with no restart, and a choice of Local or Realtime stays. With no key the Jarvis page asks for none; the OpenAI key row under Details > Voice offers Add key.
- Jarvis on GitHub Copilot can use its tools: it reads skills with Help and lists, reads and changes files through Jarvis's own file tools, which ask you before a delete as with the other AI models. Before, Copilot got none of Jarvis's tools, and a file tool call ended the conversation.
- Jarvis's cloud voice is OpenAI's Realtime voice, which replaces the earlier cloud voice. Settings > Voice > Voice provider offers Local and Realtime, and Realtime key names the OpenAI key it uses. OpenAI hears you and speaks; the AI model you chose answers each request, and the voice reads its reply aloud word for word.
- Settings > Appearance has a new Sounds page. It lists the sounds of each enabled plugin: a new notification, the dictation tones and Jarvis's feedback tones. A notification has a list of sounds with Off first, and Test plays the chosen sound; it plays no sound until you choose one. The dictation tones and the Jarvis tones are each On or Off.
- Dictation sounds on the Sounds page turns voxtype's own tones on or off: VGS changes the setting in your voxtype config and restarts voxtype. The page shows the value your voxtype config holds, so a change you make in voxtype's Configure screen shows there too.
- Jarvis's Feedback sounds switch moves from the Jarvis page to the Sounds page.
- A plugin declares its sound events in the new manifest key `sounds` and plays one with `shell.sounds.play` through capability `sounds`. An event whose value another program holds is `held`: the plugin states the value and applies the page's choice with `shell.sounds.hold` and `shell.sounds.report`. Capability `soundSettings` lists every event and writes the choices, shell.json `sounds`. `pw-play` is a core requirement.
- The Fonts page's Terminal list holds only fixed-width fonts that draw letters, digits and punctuation, which fontconfig lists, so icon and emoji fonts stay out of it. Both lists show each family once, with no entry for a style such as Light, and a font you set stays in its list. The Fonts plugin needs `fc-list`, and the Arch, Fedora and nix packages and the installer add fontconfig.
- Settings > Appearance has three new pages. Motion turns animations on or off and sets their style, Smooth or Snappy, and their speed, for the shell and, with Window animations on, for your windows. Windows sets the corner radius of windows, flyouts and grouped window tabs, and the window border width. UI sets the corner radius of buttons, text fields and segmented controls. Each value shows Set by theme until you change it, and Use theme value puts the theme's value back. The values live in shell.json `appearance`, which the new capability `appearance` writes. With no value set, every theme draws as before.
- Settings > Appearance has a Fonts page. Interface sets the font of the shell's text: body text, headings, labels, buttons and the bar; code and key names keep the theme's fixed-width font, and the launcher and notifications keep their own. Terminal sets the font of Kitty and Ghostty through the theme files VGS writes for them, so it applies while a theme is applied. Each shows Set by theme until you choose a font. With no font set, the shell and both terminal files are as before. The token table adds `font.family.caps`, the family of labels, buttons and the bar, which follows `font.family.mono` unless a theme sets it. `vgshell theme follow` applies the theme again when the terminal font changes.
- The Themes plugin's Apply theme borders, Apply theme corners and Apply theme animations switches are removed. Their off state is Use my Hyprland value on the Windows page, and window animations are the Motion page's Window animations switch, off by default.
- `qs.Ui` adds `ValueSourceRow`, the one row for a value that maps to a Hyprland option: it says whether the theme, you or your Hyprland config sets the value and offers the way back. Mouse uses it. `SavedSlider` is the slider those pages save on release.
- Mouse settings show the value Hyprland applies for a setting VGS does not set. After Use my Hyprland value, Pointer speed reads your config's value, not 0.00×. The `hyprland` capability adds `values`, Hyprland's own value of each of a plugin's options the layer does not write.
- The theme browser opens on `SUPER+SHIFT+T` and the wallpaper browser on `SUPER+SHIFT+W`. `SUPER+CTRL+T` and `SUPER+CTRL+W` no longer open them.
- The theme browser's selected card shows a screenshot of the theme on a desktop, which every bundled and catalog theme ships as `preview.jpg`, in place of the desktop it drew from the theme's colours. An installed catalog theme keeps its catalog screenshot. A theme without one shows its first wallpaper, else its background and name. `vgshell theme preview` is removed.
- A dropdown's title switch that controls less than the title names shows what it controls in a small dim label at its left: "Wi-Fi" in Network, "Tailscale" in VPN. Bluetooth's switch shows no label.
- The VGS logo is a new drawing: the letters in solid blocks with a shaded shadow. Floating terminals draw it in the theme accent.
- The bundled `light` theme is removed; `vgs` is the one bundled theme. The light themes are in the theme catalog, such as `flexoki-light`, which the theme browser installs.
- New plugin Clipboard, `vgs.clipboard`: a history of the last 500 text and image copies. `SUPER+CTRL+V` opens it. Typing filters the entries, Enter pastes the selected entry into the application that had the keyboard, and Ctrl+P pins an entry. A copy that a password manager marks as secret is never recorded. The plugin is on by default and saves the history to disk; Shift+Delete in the history clears it.
- A TUI's `requires` may be an empty list: the script needs none of the plugin's requirements, so a missing command never holds it back. Automations' run transcript and Updates' Update one source declare it.
- Voice and Web Apps are on after an update that brings them, as every new plugin is: Voice's mic shows in the bar. A plugin you turned off stays off.
- A shortcut with more than one key shows them in one row in Settings and Key Hints, each key apart with "or" between them, such as Right Alt or Right Ctrl. Left and Right pick a key, Delete or the remove button takes it out, and the add button listens for another.
- Set up in Voice settings on a system without voxtype offers to install it, then runs the rest of the setup. Any plugin's setup screen that a missing command held back opens once the requirement notice installs that command; Not now cancels it.
- `ListItem` of `qs.Ui` draws its text and its secondary line as plain text. A tag in a row's text is drawn as text, never as markup.
- The Arch and Fedora packages install the browser theme writer and its sudoers rule, so Chromium, Chrome, Edge and Brave follow the theme for every user with no setup step. A home install keeps the one-time Install browser theming step. The Settings window checks the system again each time it opens, so the Browser theming row shows a setup run from a terminal while the shell ran.
- System → Displays can set a display's resolution, refresh rate, scale and orientation. A guarded trial applies the change first, and Keep saves it into the generated Hyprland layer.
- `qs.Ui` adds `FormRow`, the one key/value row that `Field` and the Settings page now draw with, with an optional message line under its control; `DeviceRow`, a list row for any device with a battery or level badge, actions and an overflow menu; and `LevelOsd`, the card of a volume or brightness display. New `osd` and `deviceRow` theme tokens size the display and set the battery thresholds.
- Slack photos and AI Gateway credits have visible Settings switches and masked connection fields. Slack setup supplies the app text and opens Slack Apps. AI Gateway setup opens Vercel to create a key. Both features are off by default. The manifest `extras` key and its hidden-feature filter are removed.
- Jarvis adds Talk, Mute and Stop keys, hold or toggle mode, and persistent privacy mute. Key tests use a private scripted engine. The installed daemon remains unconfigured and captures no audio.
- Menus and select lists fill their rows to the border: a hover or selected row meets the list's top and side edges, the row insets its own text, and the scroll bar draws over a strip each row keeps clear. The `menu.padding` token is removed, and a theme that sets it is refused; `menu.item.radius` now follows `menu.radius`.
- Settings Status and Requirements rows are divided into groups: 4 px between a row's own lines, 12 px and a faint hairline between rows, from the new `groupList` tokens and the `GroupList` component.
- A key/value label and its value read as one pair: labels, section headings, buttons, badges and key caps draw at 12 px, a read-only value draws in the new 13 px `text.value` role, and the label column is 140 px wide.
- Jarvis adds one-click local voice setup with pinned Python packages, model verification and a real bundled-clip probe. Failed setup clears readiness. Settings rechecks after the setup terminal closes.

- Jarvis adds bounded account discovery, user-added directories, existing keyring references and a floating Accounts terminal. Settings offers discovered brain accounts. Explicit API and local Verify use the outbound door for one small inference request. Login hints never mean Verified. Subscription and speech-only handoffs remain unavailable.
- Jarvis adds a masked Add key floating terminal, libsecret storage and metadata-only key presence in Settings. Provider keys stay out of files, command arguments, logs and status. The reference API supports future provider adapters and the accounts picker.
- Settings schema strings must declare `presets` or `optionsFrom`. Plugin authors replace free text with presets, and use `allowCustom` when users can still type a fitting value. `Field.compact` and the `row.compactHeight` theme token are removed; plugins and themes use the single inline row height.
