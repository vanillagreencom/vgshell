# Dev Tools

Dev Tools installs, updates, pins and removes developer tools: coding agents, apps, command-line tools, languages, editors, databases and terminals. Its Tools page also shows the VGS version and the tools VGS is missing.

![The Dev Tools window listing coding agents](../../../docs/images/plugins/vgs.devtools-window.webp)

## Features

- A list of tools with search and Installed, Updates and Not installed filters.
- Install, update or remove a tool. Keep version holds a tool at its version until you choose Allow updates, and Roll back puts its earlier version back. Each change runs in a floating terminal.
- The heading and the Update button count only installed, unpinned tools in the catalog that offer Update and for which mise reports a newer version.
- A Dev Tools category in the launcher that installs a missing tool before it starts it.

## Setup

Dev Tools manages tools with mise. While mise is missing, select Install beside it under Needs attention, at the top of the plugin's Settings tab.

<details><summary>Show command</summary>

```bash
vgshell pkg run install mise
```

</details>

| Setting | What it changes |
| --- | --- |
| Show all tools in the launcher | Shows every tool of the list in launcher search. |
| Add tool commands to the terminal | Lets a terminal start a tool by name, and installs the tool the first time you use it. |

[developer.md](developer.md) states the catalog, the engine, the window and the launchers.
