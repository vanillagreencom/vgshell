# What can Jarvis Voice's AI model read and do?

Jarvis Voice can use a model on this computer, an app you signed in to or an API key you added. You choose it under AI account. The model reads your instructions, skills and notes from your Home folder. It acts on this computer only through Jarvis Voice's own actions. The action check runs each action, asks you first or refuses it.

```mermaid
flowchart LR
    Home[Home folder] -->|instructions, skills, notes| Model[AI model]
    You[You] -->|request| Model
    Model -->|proposes an action| Check[Action check]
    Check -->|runs it| Action[Action on this computer]
    Check -->|asks you| You
    Check -->|refuses it| Model
    Action -->|reports what it read back| Model
```

## A model on this computer

In Jarvis Voice settings, look under AI model for [Local model](page:vgs.jarvis/Settings/localModel). Jarvis Voice checks how much memory your NVIDIA graphics card has. It leaves room for dictation, the voice of Jarvis and your desktop. If no tested model fits, the row says why.

Bonsai 2 27B answered all ten questions correctly in each of three tests on an NVIDIA GeForce RTX 5090. It used up to 11,132 MiB of graphics memory. The median time to the first word was 0.35, 0.31 and 0.36 seconds after the model received the tool result or the question. The first answer after loading the model took longer.

Set up local model lists each model with its graphics memory and test score. Only a model that fits now is available. Jarvis recommends a model only if it answered every test request correctly. A model that made mistakes can get your requests wrong too. After you choose, the window shows its download size and license. It also shows what Ollama needs if you have to install it. Ollama runs the model on this computer. Setup stops if Ollama accepts connections from other computers.

After you agree, the window shows how much of the download is complete. Press Ctrl+C to stop the download. If the model is already here, setup can test it without another download.

Jarvis Voice changes your choice only after the model passes a test request with a tool. This ends the conversation. The window lists the backups that can get your instructions and your last request over the internet. Keep them puts your previous choice first. Use only models on this computer removes them from Backup models after the test passes. A backup can send your last request elsewhere, as [What leaves my computer when I use Jarvis Voice?](HIW-what-leaves.md) explains.

## A stopped download or test

If the connection breaks while Ollama checks the files, it may still finish. Use Check again to see if the model is available. If it still does not appear, restart Ollama and use Check again. You can start setup again once Jarvis Voice confirms the restart and sees that the model is absent. If it cannot confirm the restart or read the list, it keeps waiting.

If the model is there but not tested yet, use Set up local model to try again or Remove to take it off this computer.

Remove lets you choose one model and shows how much disk space you could get back. If you use that model now, the question names the next choice and says if your requests then go over the internet. After removal it shows how much space you got back. Jarvis Voice leaves your own models alone. If you replaced a model with a different version, it keeps that version too. Models can share files, so you may get little space back. Ollama stays installed and keeps running if you have other models.

If Jarvis Voice was using the removed model, it uses the first remaining backup. With no backup, you can choose another model under AI model.

## The app and account

AI account on Settings names the app or key. An app is Claude Code, Codex, GitHub Copilot or Pi, with the account you signed in to in that app. A key is one you added for an AI provider under Accounts and keys on the same tab. Backup models lists the models Jarvis Voice tries in order when the answering app refuses or stops; a backup receives your instructions and the last request, not the earlier conversation.

Jarvis Voice runs an app in a private folder of its own, never in your Home folder, with the app's own memory and its own tools off. The app reaches this computer only through Jarvis Voice's actions. When the Account is an app, Jarvis, the long-running session, starts with that same app and account.

With OpenAI Realtime or Gemini Live, the cloud voice only hears you and speaks the AI model's words. It reads nothing from your Home folder and takes no action.

## What it reads from your Home folder

At a conversation's first turn, the AI model receives the Jarvis persona, your `AGENTS.md` instructions, the list of your skills and your memory index. An edit you make to them reaches the next conversation. During the conversation it reads a skill when it needs one, and searches and reads your notes. [What belongs in my Jarvis home?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-home.md) and [What does Jarvis remember?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-memory.md) explain those files. Jarvis Voice gets only the private skills whose own file has `jarvis-voice: true` at the top, in its front matter. Your other skills stay with Jarvis in the terminal.

The AI model can add or replace a note. The [Notes from outside](page:vgs.jarvis/Settings/memoryNotes) setting in Safety controls notes from a turn that read a file, the screen, a web page or an agent's output. Ask first is the default: the note waits until you choose Save note or Delete note in the Jarvis window. Save automatically saves new notes and replacements at once. Both choices keep the note's sources. Notes already waiting still need Save note or Delete note.

## What it does by itself

The AI model works with windows, workspaces, applications, files, the clipboard, media, volume, brightness and notifications. It reads the screen, with Private windows black. It runs commands with your files protected and uses a browser of its own that has none of your own sign-ins. It starts coding tasks and hands work that needs Jarvis to Jarvis, as [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md) explains. A few short spoken commands, such as changing the volume or the workspace, run without asking the AI model.

File actions reach only your home directory. They never reach your keys and passwords, your browser profiles, your app accounts or VGS's own files, and in your Home folder they reach only its `state` folder.

## Web questions and cost

When the conversation already uses your stored OpenAI key, the AI model can answer live web and news questions with one search. The question goes to OpenAI and its search service. The answer includes its sources. Requests to your other agents and about your accounts still go to Jarvis.

Weekly OpenAI limit on Settings stops search when Jarvis Voice's counted spend over the last seven days reaches your amount. Voice keeps working. An in-progress search can take the total above the limit. Jarvis Voice keeps usage counts and priced costs in its private audit; a response with missing usage or an unknown price stays unpriced. The report's cost is the priced subtotal, not a claim about unpriced calls or other clients using your key. Your OpenAI dashboard owns the project's separate monthly hard limit.

## The action check

Every action passes one check before it runs, whether the AI model asks for it or the app asks permission for one of its own steps.

| The action | What the check does |
|---|---|
| Reading, and changes you can undo, such as going to a window, opening an application, playing media or setting the volume | Runs it |
| Writing a new file, moving a file or closing a window | Runs it |
| Typing, pressing keys or clicking in an application | Asks once for that application while the conversation stays open |
| Running a command, starting a coding task, handing work to Jarvis on the main computer, or sending a form in the browser | Asks every time |
| Deleting a file, replacing an existing file, or changing a file that starts programs, such as your shell's startup files or your Hyprland configuration | Asks, and takes only the button or the Say yes to Jarvis key, not your voice |
| Typing into a terminal, VGS, the lock screen, a password prompt or a password field, or an app running its own command without protection for your files | Refuses |

After a turn reads a file, the screen, a web page or an agent's output, every change, command or typing in that turn asks first, except for [notes](#what-it-reads-from-your-home-folder), which follow your setting. The question shows on screen. Answer it by voice, with its button, or with the Say yes to Jarvis and Say no to Jarvis keys. A question you leave unanswered for a minute lapses, and the action does not run. Check Always allow before you answer Yes, or press the Say yes to Jarvis and always allow this key, and Jarvis Voice stops asking for that kind of request, the one the box names: commands in that folder, typing in that application, deleting that file, or that content to those services. It stops asking after a turn read outside content too. Always allowed on Settings lists each one, and Remove makes it ask again. On a second computer, the Jarvis package decides whether sending a request to the main computer asks: [How does a second computer reach the main computer?](HIW-satellite.md#the-forward).

Jarvis Voice reports an action as done only when it reads the effect back. When it cannot tell, it says the result is unknown. [How does Jarvis use my computer and accounts?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-tools.md) explains how Jarvis, the long-running session, decides its own actions.

## Your choices

AI account and Backup models choose the AI model. They are Jarvis Voice's alone: a change never stops or starts Jarvis, the long-running session. Home folder chooses the folder, and Edit beside Instructions on Settings opens your instructions. Screen sharing with AI and Private windows choose what a screen read may send. Changing the AI account, the Model or the Home folder ends the conversation.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [How long does Jarvis Voice remember a conversation?](HIW-conversations.md)
- [What leaves my computer when I use Jarvis Voice?](HIW-what-leaves.md)
