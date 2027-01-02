# How does a second computer reach the main computer?

The main computer is the one that runs Jarvis, the long-running session. A second computer is any other computer with Jarvis Voice. It does not start Jarvis in the terminal by itself. There, Jarvis Voice does local work itself and sends work that needs Jarvis to the main computer. The Jarvis package in each computer's Home folder records which computer is the main one and whether sending a request asks you first.

```mermaid
flowchart LR
    You[You] -->|ask on the second computer| Voice[Jarvis Voice]
    Voice -->|does local work| Local[This computer]
    Voice -->|sends the request| Package[Jarvis package on this computer]
    Package -->|delivers or keeps trying| Main[Jarvis on the main computer]
    Main -->|returns the answer| Voice
    Main -->|asks about one step| Voice
    You -->|answer by voice or on the card| Voice
    Voice -->|sends your choice| Main
    Main -->|sends an unanswered question, a late answer or a file| Slack[Your Slack channel]
```

## Choosing the main computer

The computer where you set up a new home folder is the main computer. On every other computer, use Set up beside Home folder, under Needs attention on Settings, and answer that Jarvis already runs on another computer. Then enter the main computer's name as your network knows it, a colon, and the path of its home folder, such as `cachy:/home/you/Jarvis`. Change beside Main computer on Settings changes this later: it shows the current choice and asks before it makes this the main computer.

Set up copies the home folder of the main computer into this computer's Home folder, as a private copy. The Jarvis package in that copy then keeps the main computer's name. VGS keeps no copy of it. Both computers read the same notes, which only the main computer writes, and your keys and passwords stay on the main computer.

On the main computer, Main computer on Settings reads This computer. On a second computer it shows the main computer's name, whether it answered and when the Jarvis package last checked. The second computer hides Start with the computer and Conversation at start, and keeps their values for when it becomes the main computer again. The Jarvis window also shows whether the main computer answers, or what keeps a request from reaching it and where to fix it.

## The forward

On a second computer, Jarvis Voice still does local work itself: windows, applications, files, the screen, its own browser and coding tasks, which run there in its task window. [What can Jarvis Voice's AI model read and do?](HIW-ai-model.md) explains that work.

Work that needs Jarvis goes to the main computer. This is the forward. A request to your other agents or about one of your accounts is one example. The forward confirmation setting of the Jarvis package decides whether Jarvis Voice asks you first:

- Without forward confirmation, which is the default, Jarvis Voice forwards the request with no question. It refuses a request from a turn that read a file, the screen, a web page or an agent's output, because no one approved that exact request. Stop forwarding is not offered, because there is nothing to stop.
- With forward confirmation, Jarvis Voice shows the request's text and asks you to confirm the forward, by voice or on screen. If you allow forwarding for the live conversation, later requests in it go without a question until you say "stop forwarding", press Stop, end the conversation or turn the setting off. A request from a turn that read outside content still asks each time.

With the setting on, the question also offers Always allow when this computer's Jarvis package supports it. Check it before you answer Yes, and later requests from this computer to that main computer go without a question. A request from a turn that read outside content still asks. The question that allows forwarding for the live conversation does not offer Always allow. Saying "stop forwarding" ends only the conversation's permission, and Jarvis Voice tells you when Always allow is still saved. Turning the setting off and on again keeps Always allow. Changing the main computer or the Home folder asks again. Always allowed on Settings lists the permission, and Remove makes Jarvis Voice ask again, also for a request still waiting in this computer's outbox. With an older Jarvis package, the question offers no Always allow and asks each time.

Jarvis Voice then hands the text to the Jarvis package and says "Let me check my main brain for that." In speech, Jarvis Voice calls Jarvis's long-running session "my main brain". The forward carries your request's words only. It does not say who spoke. A confirmation approves the forward alone, not any action on the main computer.

## Notes on a second computer

A second computer never writes its own notes. When you ask Jarvis Voice there to remember something, it forwards your words to the main computer as a request, like any forward. It then says it sent the request to your main computer, or that it is holding the request and will send it. It never says the note is saved. Jarvis on the main computer writes the note in its home folder. The second computer reads the note after its copy next pulls the changes of that folder. Neither VGS nor the Jarvis package runs that pull, so schedule one yourself, such as an hourly `git pull` of the copy.

## A question from the main computer

Spoken approval starts off. Jarvis asks in Slack by default. With spoken approval on in the Jarvis package on both computers, Jarvis Voice can ask about one step of a request you spoke. On the main computer the same setting applies to requests you make there. A payment question names the amount, currency and recipient. Jarvis Voice shows the whole question on the card and reads the same words. With ElevenLabs, the question goes to ElevenLabs for speech.

Press Yes or No on the card. To answer by voice, wait until Jarvis finishes speaking. Hold Talk even if you usually tap it. Wait a second, say “yes” or “no” and release Talk. Jarvis records how you answered. Anyone near the microphone could answer. A Yes covers that step alone, and a No ends the question.

The voice of this computer and ElevenLabs support these questions. With OpenAI Realtime or Gemini Live, Jarvis asks in Slack. A question also goes to Slack if it cannot fit on the card or has less than a minute left. If a question is still open and unanswered at its deadline, Jarvis sends it to Slack once.

## Delivery and the answer

When the package delivers the request, Jarvis Voice says it reached the main computer. When the package cannot deliver it yet, the request waits in this computer's outbox, and the Jarvis package keeps sending it. Jarvis Voice says the request is queued and not delivered yet, with the cause of the last attempt when the package gives one.

Jarvis on the main computer acts on the request under its own rules. Jarvis Voice watches for the answer and delivers it in the conversation: it speaks the answer at the next pause while the conversation is open, or shows a notification that opens the answer in the Jarvis window when the conversation ended or voice is muted. Your Slack channel also shows a final answer that arrives more than ten minutes after the request and an answer with a file. [How do requests and decisions reach Jarvis?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-messages.md#a-second-machine) explains a second machine from the Jarvis package's side.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [How does Jarvis start when I sign in?](HIW-startup.md)
- [What leaves my computer when I use Jarvis Voice?](HIW-what-leaves.md)
