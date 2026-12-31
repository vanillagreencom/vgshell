# How long does Jarvis Voice remember a conversation?

When you choose Close Jarvis, your next call starts fresh. Stop interrupts a reply or task and keeps the conversation open. Earlier messages remain available in the Console's History.

```mermaid
flowchart LR
    Open[Talk opens] --> Conversation[Conversation]
    Conversation -->|30 quiet minutes| Kept[Context kept in memory]
    Kept -->|Talk opens again| Conversation
    Conversation -->|Close Jarvis or New conversation| Fresh[Fresh context]
    Fresh -->|next request| Conversation
```

## Closing Talk

Press Talk again to close the call, whatever Jarvis is doing. Words it has not answered are dropped. While a confirmation card is showing, Talk records your answer instead. With Hold to talk on, releasing the key sends your words, and a silent recording closes the call, except when answering a confirmation card. Close Jarvis ends the call even while a reply or approval is pending.

When the sound never pauses long enough, Jarvis Voice closes the call after about two minutes and sends nothing. A notice says so.

After 30 quiet minutes, Jarvis Voice closes the microphone and voice connection automatically. In that case, the next call can continue the context the AI model kept in memory.

## Starting fresh

New conversation, in the J’s menu and the Console, clears the AI model's context and leaves the conversation open or closed as it was. Jarvis Voice shows a notice that it started a fresh conversation.

A conversation holds at most 40 of your turns. Your next message after that starts a fresh context, and Jarvis Voice still answers it. A notice says the conversation reached its memory limit.

A change on Settings to the Provider and key, the Model, the Backup models, the voice Provider or the Home folder ends the conversation, and the next one starts fresh. A restart of VGS or of Jarvis Voice keeps no context, since Jarvis Voice stores none on disk.

## What stays

The Console's History keeps the messages of earlier conversations. Your Jarvis home keeps your instructions, skills and memory notes, and each fresh context reads them again at its first turn. A fresh context never starts from a summary of the earlier conversation.

Jarvis, the long-running session, keeps its own conversation apart from Jarvis Voice. [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md) explains how it continues.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [What can Jarvis Voice's AI model read and do?](HIW-ai-model.md)
