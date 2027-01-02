# Automations

Automations runs commands and copies folders at set times. It keeps each run's output and sends an alert when an automation starts failing. It is for anyone who wants a backup, a sync or a script to run on its own.

![The Automations window with scheduled jobs](../../../docs/images/plugins/vgs.automations-window.webp)

## Features

- A window to write, schedule and preview your automations, with the history of every run.
- Schedules from once to every N seconds, minutes, hours, days, weeks, months or years, in local time or UTC. The shortest interval is 10 seconds with the system scheduler, or 1 minute with cron.
- A pause between runs for every N seconds, minutes or hours schedules: Automations skips a run that comes too early after the last run ended, and Run now never waits for it.
- An end date, or for daily and longer schedules a number of runs.
- Per automation: a shell command, the time to stop it after, the folder it starts in and catch-up of runs missed while the computer was off or asleep.
- Run now, and the output of every run.
- An alert on the first failed run, at most one reminder a day while the runs keep failing, and a notification when a run works again.
- A Copy a folder form, opened by Add sync job in Local Sync: choose the From and To folders and rsync or Unison, and Automations writes the command. With rsync, files with the same name in the To folder are replaced, and no other file there is deleted. With Unison, changes and deletions in one folder are made in the other folder too.
- Needs the internet, on for a new automation and off for a folder copy, waits for internet access before a run. Turn it off for a local command.
- Runs continue when VGS closes.

## Setup

Automations ships with VGS and is on by default. With the system scheduler, scheduled runs stop when you log out unless you allow them while you are logged out. Runs scheduled through cron continue after logout.

To allow runs while you are logged out, select Allow beside While you are logged out, under Extras on the plugin's Settings tab, or Run automations while logged out in the launcher. Either opens a floating terminal that asks, then turns it on.

<details><summary>Show command</summary>

```bash
loginctl enable-linger
```

</details>

| Setting | What it changes |
| --- | --- |
| Keep history | How long to keep each run's history and output, from 1 to 30 days. |

[developer.md](developer.md) states how a run works, the files and the plugin's command.
