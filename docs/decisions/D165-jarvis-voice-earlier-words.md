# D165: Jarvis Voice carries earlier words into a fresh call

[← Decision Index](INDEX.md)

**Date**: 2026-12-31

**Status**: Active

**Research**: [VGS-3004](https://linear.app/vanillagreen/issue/VGS-3004)

**Supersedes**: [D146](D146-user-ended-voice-calls.md) and [D121](D121-conversation-transport-lifetimes.md) for brain retention across calls.

**Decision**: Every close ends the brain and its authority. Jarvis Voice keeps up to eight completed exchanges for twelve hours each in daemon memory. It judges the labelled words again for the new recipients. It carries the user's question and a clean reply or a fixed mark for an omitted answer. Stop interrupts work in the open call. New conversation, a change of home or a restart clears the words. Lock prevents use until unlock.

**Why**: The owner wants to ask a follow-up an hour after closing a call. His computers lock in minutes. A fixed mark tells the model that a question already had an answer even when the answer depended on a tool.

**Rejected**: Suspending the program would preserve tool results and unfinished work. Reading Console history would mix completed exchanges with other messages.

**Revisit when**: The owner changes the lifetime or asks to carry tool results across calls.
