# Jarvis

Jarvis is a voice assistant for your desktop. Talk or type to the AI model you choose, or ask it to work with your windows and files. It asks before it deletes a file or submits something in its browser.

![Jarvis Console with a conversation in the dark theme](../../../docs/images/plugins/vgs.jarvis-page.webp)

![Jarvis Console with a conversation in the light theme](../../../docs/images/plugins/vgs.jarvis-console-light.webp)

## Features

- Press Talk to open a conversation, or choose Hold to talk to use the microphone only while you hold the key.
- Hear and speak on your computer with Local voice.
- Choose OpenAI Realtime, Gemini Live or ElevenLabs for cloud voice.
- Speak in a voice recorded on your computer after cloned-voice setup.
- Use Claude Code, Codex, GitHub Copilot, Pi or an AI provider key, with backup models.
- Change volume or workspace with short spoken commands.
- Work with windows, applications, files, clipboard, media and notifications.
- Read your screen with private windows hidden, and run commands in a sandbox.
- Use a private browser that asks before it submits.
- Read what waits for your answer in the Console's Owner Tasks, and answer it there.
- Read conversations, coding tasks and refused actions in the Console's History.
- Share your instructions, skills and memory notes with every answering AI model.
- Start or resume Jarvis, your long-running session, and hand it work that needs it. On a Jarvis satellite, forward that work to Jarvis main.
- Keep provider keys in your desktop keyring.
- Mute Jarvis's voice and read its replies on screen.

## How it works

This plugin is Jarvis Voice, the voice session on your computer. Each conversation asks the AI model you choose, which reads your Jarvis home and acts on this computer after its action check. Work that needs Jarvis, your long-running session, goes to Jarvis on Jarvis main, or by a forward from a Jarvis satellite.

| Your question | Read |
|---|---|
| How does Jarvis Voice work with Jarvis? | [Jarvis Voice](documentation/HIW-jarvis-voice.md) |
| What can Jarvis Voice's AI model read and do? | [AI model](documentation/HIW-ai-model.md) |
| How long does Jarvis Voice remember a conversation? | [Conversations](documentation/HIW-conversations.md) |
| How does Jarvis start when I sign in? | [Startup](documentation/HIW-startup.md) |
| How does a Jarvis satellite reach Jarvis main? | [Satellite](documentation/HIW-satellite.md) |
| What leaves my computer when I use Jarvis Voice? | [What leaves](documentation/HIW-what-leaves.md) |

## Setup

Jarvis comes with VGS. Open Plugin settings from the launcher and choose Jarvis. If Enabled is off, turn it on at the top of the page. Then, on its Settings tab:

1. Choose a Provider and key under AI model. Add API key under Providers and keys stores a provider key. If the app you chose is signed out, Sign in beside AI model, under Needs attention, uses the app's own sign-in.
2. Choose a Provider under Voice. Choosing a cloud voice with no key opens Add API key. For Local, select Set up local voice beside Voice, under Needs attention. Run Check microphone when the same row offers it.
3. When nothing is left under Needs attention, tap Talk, Super with J, and speak.

The orb shows at the bottom middle of the screen while a conversation is open, or at the top middle with Orb place on Settings. It stays in that place. Its look shows what Jarvis is doing; rest the pointer on it to read the state's name. Orb style on Settings chooses its look. Text shows beside the orb only when the orb cannot say it: your words for a moment, a question, a running screen task, Jarvis's words while its voice is muted, and a problem you can fix. Stop shows beside the orb while work can be stopped. Send shows in its place only when the room never goes quiet, so Jarvis cannot tell that you stopped speaking. Hover over the orb, or press it, for More: mute Jarvis or the microphone, close the call or hide the orb. The J’s right-click menu also offers these controls and Key hints. Muting the voice leaves replies on screen. Muting the system microphone silences it for other applications too; Talk still opens a conversation.

Click the J in the bar to open the Console. Close Jarvis in More ends the call. Closing the Console window leaves the call open. Change shortcuts under Keys on Settings. Turning Enabled off stops Jarvis Voice and leaves Jarvis, your long-running session, running. Stop beside Jarvis session on Settings stops it.

With Hold to talk off, press Talk once and speak. Jarvis sends your words when you pause: after 1.2 seconds, or after 3 seconds when your last word leaves the sentence open, as in “Open the browser and”. The orb draws together and turns blue just before that, and speaking on keeps it one request. Jarvis listens again after each answer. Press Talk again to close the call at any time. Words Jarvis has not answered are dropped.

If the sound never pauses long enough, as beside a television, Send appears beside the orb after 15 seconds. If you leave it, the call closes a minute and a half later and nothing is sent.

With Hold to talk on, hold the key while speaking and release to send. While a confirmation card is showing, Talk records your answer. Stop interrupts work and keeps the call open. Close Jarvis ends the call. Say “New conversation” to start fresh.

While a call is open, music and video in other programs play quietly. They return to their own volume when the call ends. If you change a program's volume during the call, your change stays. A call in another program keeps its volume only if that program marks its sound as a call.

Screen to cloud chooses Ask me first, Send without asking or Never send for sending screen images or text outside your computer. Private windows chooses which windows Jarvis paints black before it sends a screenshot. Titles do not reliably identify private browsing.

Home folder is your Jarvis home, which holds your instructions, skills and notes. Choose a new folder there, then use Set up beside Home folder, under Needs attention: kendex installs the Jarvis package in the folder. On a second computer, Set up asks whether Jarvis already runs on another computer and then copies that computer's home, so both computers share one home. When Jarvis package, under Home folder on Settings, offers Update, kendex installs the newer packages. On a second computer, the home changes only from the main computer, so its rows offer no Update. Use Edit beside Instructions, in the same place, to change your instructions, your home's whole AGENTS.md. Start or resume Jarvis from the Jarvis session row on Settings; voice and chat work without Jarvis. Start at sign-in and Session at sign-in choose whether and how it starts when you sign in. Replies on Settings shows the Technical and Style choices your Jarvis home holds, and changes them; Jarvis Voice writes its replies with them.

The mail tool that carries agent fleet requests comes with the Jarvis package that Set up installs. Jarvis installs nothing when it starts or opens a home folder. The computer where you set up a new home is Jarvis main, the computer that runs Jarvis; each computer that copies its home is a Jarvis satellite and starts no Jarvis session by itself. The Jarvis package decides whether a forward to Jarvis main asks you first. By default it does not. Jarvis main's answers come back in your conversation.

A missing tool has an Install button on Settings: under Needs attention when Jarvis needs it, else beside the setting it serves or under Extras. With GitHub Copilot, turn Copilot Memory off in [GitHub Copilot settings](https://github.com/settings/copilot/features); Details links to that account setting too. Local voice uses the system default microphone, which you can change under Sound in System Settings. Set feedback tones under Sounds in that window.

Cloned voice is optional and starts off. With Local selected, use Set up cloned voice beside Voice recording, under Cloned voice on Settings, with your own voice or the speaker's permission. It needs the Large local voice model and an NVIDIA graphics card; the recording and model stay on your computer. ElevenLabs voices you design or clone on its site appear under Voice after you select its key.

## Licence

[MIT](../../../LICENSE). The private-browser skill is [Apache-2.0](backend/skills/browser/LICENSE).
