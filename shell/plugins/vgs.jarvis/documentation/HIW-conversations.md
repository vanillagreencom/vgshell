# How long does Jarvis Voice remember a conversation?

Jarvis Voice can pick up where you left off. It keeps your last eight completed exchanges in memory for up to twelve hours each. Say “New conversation” to start fresh.

```mermaid
flowchart LR
    Call[Open call] -->|Close or quiet| Words[Earlier words]
    Words -->|Ask a follow-up| Next[New call]
    Call -->|New conversation| Fresh[Start fresh]
    Words -->|New conversation| Fresh
```

## Closing Talk

Press Talk again to close the call, whatever Jarvis is doing. Words it has not answered are dropped. While a confirmation card is showing, Talk records your answer instead. With Hold to talk on, releasing the key sends your words, and a silent recording closes the call, except when answering a confirmation card. Close Jarvis ends the call even while a reply or approval is pending.

When the sound never pauses long enough, Jarvis Voice closes the call after about two minutes and sends nothing. A notice says so.

After 30 quiet minutes, Jarvis Voice closes the call automatically. Stop interrupts a reply or task and keeps the call open.

## Picking up where you left off

Ask “and what about Tuesday?” after a call about Monday. Jarvis shows a notice when it uses earlier words. It keeps your question and can keep its reply. If the answer came from a tool, such as a calendar, Jarvis leaves the answer out and checks again when needed. Each call needs its own permissions.

A screen lock pauses access to the words. Changing the AI model or voice ends the call. Jarvis checks what it can share with the new model and voice before it uses earlier words.

## Starting fresh

New conversation, in the J’s menu and the Jarvis window, clears the AI model's context and leaves the conversation open or closed as it was. Jarvis Voice shows a notice that it started a fresh conversation.

A conversation holds at most 40 of your turns. Your next message after that starts a fresh context, and Jarvis Voice still answers it. A notice says the conversation reached its memory limit.

Changing the Home folder or restarting VGS or Jarvis Voice clears the earlier words.

## What stays

The History of the Jarvis window keeps the messages of earlier conversations. Your Home folder keeps your instructions, skills and notes, and each fresh context reads them again at its first turn.

Jarvis, the long-running session, keeps its own conversation apart from Jarvis Voice. [How does work continue after a restart or handover?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-sessions.md) explains how it continues.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [What can Jarvis Voice's AI model read and do?](HIW-ai-model.md)
