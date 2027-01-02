# How does Jarvis Voice work with Jarvis?

Jarvis Voice is the voice session this plugin runs on your computer. Each conversation has its own AI model, which reads your Home folder, answers you and acts on this computer after the action check. Jarvis also runs as a long-running session. Work that needs that session goes to it, on the main computer, also from a second computer.

```mermaid
flowchart TD
    You[You] -->|talk or type| Voice[Jarvis Voice]
    Voice -->|asks| Model[The conversation's AI model]
    Home[Home folder] -->|instructions, skills, notes| Model
    Model -->|acts after the action check| Computer[Windows, apps, files and browser]
    Model -->|hands coding work to| Task[Coding task in the task window]
    Model -->|hands work that needs Jarvis to| Where{This computer}
    Where -->|is the main computer| Jarvis[Jarvis, the long-running session]
    Where -->|is a second computer| Forward[Send to the main computer]
    Forward -->|delivers to| Jarvis
    Home -->|instructions, skills, notes| Jarvis
```

## The conversation

Talk opens a conversation. You speak, or type in the Jarvis window. Jarvis Voice asks the AI model of the AI account you chose on Settings. That model holds only this conversation, separate from Jarvis's long-running session. Voice and typing work whether that session runs or not. [What can Jarvis Voice's AI model read and do?](HIW-ai-model.md) explains the model and the action check.

## Who does the work

The conversation's AI model does work on this computer itself: windows, applications, files, the clipboard, media, notifications, reading the screen, commands with your files protected, its own browser and notes. Each action passes the action check first.

Coding work goes to a coding task. The task runs on this computer, in the window or terminal that Task window on Settings chooses, on the main computer and on a second computer alike. You confirm its folder, agent and permission mode before it starts. The Jarvis window lists each task, and Jarvis Voice tells you when the agent reports done or failed, or stops and waits.

Work that needs Jarvis goes to Jarvis. A request to your other agents or about one of your accounts is one example. On the main computer, Jarvis Voice leaves the request for Jarvis in the terminal after the action check and says "Let me check my main brain for that." In speech, Jarvis Voice calls Jarvis's long-running session "my main brain". Jarvis acts on it when it next reads its mail. On a second computer, Jarvis Voice sends the request to the main computer instead: [How does a second computer reach the main computer?](HIW-satellite.md) explains how. Jarvis then works under its own rules, which [How does Jarvis use my computer and accounts?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-tools.md) explains.

## What each side keeps

Jarvis Voice keeps the conversation's context while the conversation lasts, and the History of the Jarvis window keeps its messages. [How long does Jarvis Voice remember a conversation?](HIW-conversations.md) explains when it starts fresh.

Jarvis keeps its own conversation, its open work and its handoffs. [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md) explains them.

Both read the same folder, which Home folder names. [What belongs in my Jarvis home?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-home.md) and [What does Jarvis remember?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-memory.md) explain the folder and its notes.

## The answer

Jarvis Voice watches for Jarvis's answer to a request it handed over. When a conversation is open, it speaks the answer at the next pause, starting with "From my main brain:". A long answer starts with "From my main brain, in brief:" and gives its opening. Otherwise it shows a notification that Jarvis answered.

## Your choices

On Settings, AI account chooses Jarvis Voice's app or key; Jarvis keeps its own. Home folder chooses the folder that both read. Start with the computer and Conversation at start choose how Jarvis starts: [How does Jarvis start when I sign in?](HIW-startup.md) explains them. The Jarvis package in your Home folder records which computer is the main one: [How does a second computer reach the main computer?](HIW-satellite.md) explains how.

## Related pages

- [What can Jarvis Voice's AI model read and do?](HIW-ai-model.md)
- [How long does Jarvis Voice remember a conversation?](HIW-conversations.md)
- [How does Jarvis start when I sign in?](HIW-startup.md)
- [How does a second computer reach the main computer?](HIW-satellite.md)
- [What leaves my computer when I use Jarvis Voice?](HIW-what-leaves.md)
- [How do requests and decisions reach Jarvis?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-messages.md)
