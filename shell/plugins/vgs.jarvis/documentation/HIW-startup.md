# How does Jarvis start when I sign in?

On the main computer, with Start with the computer on, VGS asks the Jarvis package in your Home folder to start Jarvis, the long-running session, when you sign in after a boot. Conversation at start chooses whether Jarvis resumes its last session or starts a new one. Jarvis Voice works with this setting off; only work that needs Jarvis waits for it. A second computer does not start Jarvis in the terminal by itself.

```mermaid
flowchart LR
    SignIn[You sign in after a boot] -->|Start with the computer on| Package[Jarvis package]
    Package -->|Go on with the last conversation| Resumed[Jarvis resumes]
    Package -->|Start a new conversation| New[Jarvis starts fresh]
    Package -->|Jarvis already running| Running[Jarvis keeps running]
```

## What starts Jarvis

Start with the computer is off until you turn it on, on Settings under Home. While it is on, VGS asks the Jarvis package to start Jarvis once each time the computer boots, when VGS first starts after you sign in. The package uses its configured terminal in your Home folder and the app and account Jarvis last ran with. AI account on Settings is Jarvis Voice's: it chooses who answers you in Jarvis Voice, and a change of it, Model or Effort never stops or starts Jarvis.

Start beside Jarvis in the terminal on Settings starts Jarvis at any time, with the same choice. In a folder where Jarvis has never run, Start first asks which signed-in app Jarvis runs in, once; an API key cannot run Jarvis. Stop on the same row asks first, then stops Jarvis until the next Start or boot. Turning Jarvis off with Enabled leaves Jarvis running.

On a second computer, VGS does not start Jarvis in the terminal, whether at boot or when you turn Jarvis on again, and tries no start again. Settings hides Start with the computer, Conversation at start and Jarvis in the terminal there and keeps your choices. Main computer on Settings names the main computer. [How does a second computer reach the main computer?](HIW-satellite.md) explains a second computer.

## Resume or new

Conversation at start shows while Start with the computer is on.

- Go on with the last conversation resumes Jarvis's saved conversation and checks its unfinished work. When that conversation is no longer available, a new session continues the saved work. This is the choice until you pick another.
- Start a new conversation starts fresh and continues the work saved in your Home folder. It erases none of that work.

Neither choice replaces a session that is already running. [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md) explains how the package resumes and hands over work.

## When Jarvis cannot start

The Jarvis in the terminal row on Settings shows Jarvis's state, its model and when it started. When Jarvis cannot start, the row names the cause and its fix, such as Repair for a damaged package or a link to Home folder. While Start with the computer is on, a session that could not start then shows as a warning.

A folder that is not set up cannot run Jarvis or Jarvis Voice. Set up beside Home folder, under Needs attention on Settings, sets it up for Jarvis. On a second computer, it copies your main computer's home folder instead. [What belongs in my Jarvis home?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-home.md) explains a folder that the Jarvis package sets up.

## Your choices

A change to Home folder while Jarvis runs is checked first. When the new choice passes, VGS stops that session and starts Jarvis in the new folder; when it fails, the running session stays and the row names the cause.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [How does a second computer reach the main computer?](HIW-satellite.md)
- [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md)
