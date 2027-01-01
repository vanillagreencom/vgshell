# Agent Debug

Agent Debug tells you when a program crashes or a VGS setup task fails, and offers Find out why. Find out why opens the AI agent you choose with the facts of the failure, so you get an explanation without searching logs yourself.

![The Agent Debug Settings tab with Claude Code chosen and its Muted programs list](../../../docs/images/plugins/vgs.agent-debug-settings.webp)

## Features

- A notification when one of your programs crashes, with Find out why and Mute.
- A notification when a VGS setup task, the install or update of a plugin's tools, fails, with Find out why.
- Find out why for a failed sync job: Ask an agent in Local Sync opens the draft, and Run starts the agent.
- Find out why opens Claude Code, Codex, Copilot, Pi or OpenCode in a floating terminal. The agent asks you before it runs a command.
- With Jarvis, Find out why opens an editable message in its console. Send or Enter sends it; Shift+Enter adds a line.
- At most one notification for each program or task in a minute.
- Muted programs on the Settings tab, each with Unmute.

## How it works

Agent Debug notifies you only after you choose an agent. It checks your programs' crash records and failed VGS tool installs and updates.

Find out why gives the agent the facts of the failure and asks it to read the records on this computer. It asks for an explanation without changes, with proved facts kept apart from possible causes.

Jarvis cannot read the system crash store, journal or package logs through its command sandbox. It can use the supplied failure facts and readable files in your home outside protected folders. It states what it cannot prove rather than asking for more access.

At the end, for a crash, the agent asks whether to mute that program, and mutes it only when you say yes.

## Setup

Choose an agent on the Settings tab. The list shows installed terminal agents and the receivers that are available. A saved receiver that is not available stays selected. Find out why explains the cause and offers Claude Code or Codex for that failure without changing your saved choice. A missing tool has an Install button on the Settings tab: `id` and `gum` under Needs attention, and `journalctl`, which finds crashes, under Extras.

| Setting | What it changes |
| --- | --- |
| Agent | The agent Find out why opens. Until you choose one, Agent Debug shows no notification. |
| Muted programs | The programs whose crashes do not notify you. Unmute asks before it removes a program from the list. |
