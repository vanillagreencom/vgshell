# How does a Jarvis satellite reach Jarvis main?

Jarvis main is the computer that runs Jarvis, the long-running session. A Jarvis satellite is any other computer with Jarvis Voice. A satellite starts no Jarvis session by itself. On a satellite, Jarvis Voice does local work itself and forwards work that needs Jarvis to Jarvis main. The Jarvis package in each computer's Jarvis home records which computer is Jarvis main and whether a forward asks you first.

```mermaid
flowchart LR
    You[You] -->|ask on the satellite| Voice[Jarvis Voice]
    Voice -->|does local work| Satellite[This computer]
    Voice -->|forwards| Package[Jarvis package on this computer]
    Package -->|delivers or keeps trying| Main[Jarvis on Jarvis main]
    Main -->|returns the answer| Voice
    Main -->|asks about one step| Voice
    You -->|answer by voice or on the card| Voice
    Voice -->|sends your choice| Main
    Main -->|sends an unanswered question, a late answer or a file| Slack[Your Slack channel]
```

## Choosing Jarvis main

The computer where you set up a new Jarvis home is Jarvis main. On every other computer, use Set up beside Home folder, under Needs attention on Settings, and answer that Jarvis already runs on another computer. Then enter Jarvis main's name as your network knows it, a colon, and the path of its Jarvis home, such as `cachy:/home/you/Jarvis`. Change beside Main computer on Settings changes this later: it shows the current choice and asks before it makes this computer Jarvis main.

Set up copies the home on Jarvis main into this computer's Home folder, as a private copy. The Jarvis package in that copy then keeps Jarvis main's name. VGS keeps no copy of it. Both computers read one memory, which only Jarvis main writes, and your keys and passwords stay on Jarvis main.

On Jarvis main, Main computer on Settings reads This computer. On a satellite it shows Jarvis main's name, whether it answered and when the Jarvis package last checked. The satellite hides Start at sign-in and Session at sign-in, and keeps their values for when the computer becomes Jarvis main again. The Console also shows whether Jarvis main is reachable, or what keeps a forward from working and where to fix it.

## The forward

On a satellite, Jarvis Voice still does local work itself: windows, applications, files, the screen, the private browser and coding tasks, which run on the satellite in its task terminal. [What can Jarvis Voice's AI model read and do?](HIW-ai-model.md) explains that work.

Work that needs Jarvis goes to Jarvis main. A request to your agent fleet or about one of your accounts is one example. The forward confirmation setting of the Jarvis package decides whether Jarvis Voice asks you first:

- Off, the default: Jarvis Voice forwards the request with no question. It refuses a request from a turn that read a file, the screen, a web page or an agent's output, because no one approved that exact request. Stop forwarding is not offered, because there is nothing to stop.
- On: Jarvis Voice shows the request's text and asks you to confirm the forward, by voice or on screen. If you allow forwarding for the live conversation, later requests in it go without a question until you say "stop forwarding", press Stop, end the conversation or turn the setting off. A request from a turn that read outside content still asks each time.

With the setting on, the question also offers Always allow when this computer's Jarvis package supports it. Check it before you answer Yes, and later requests from this computer to that Jarvis main go without a question. A request from a turn that read outside content still asks. The question that allows forwarding for the live conversation does not offer Always allow. Saying "stop forwarding" ends only the conversation's permission, and Jarvis Voice tells you when Always allow is still saved. Turning the setting off and on again keeps Always allow. Changing Jarvis main or the Home folder asks again. Always allowed on Settings lists the permission, and Remove makes Jarvis Voice ask again, also for a request still waiting in this computer's outbox. With an older Jarvis package, the question offers no Always allow and asks each time.

Jarvis Voice then hands the text to the Jarvis package and says "Let me check my main brain for that." In speech, Jarvis Voice calls Jarvis's long-running session "my main brain". The forward carries your request's words only. It does not say who spoke. A confirmation approves the forward alone, not any action on Jarvis main.

## Memory notes on a satellite

A satellite never writes its own memory. When you ask Jarvis Voice on a satellite to remember something, it forwards your words to Jarvis main as a request, like any forward. It then says it sent the request to Jarvis main, or that it is holding the request and will send it. It never says the note is saved. Jarvis on Jarvis main writes the note in the main home. The satellite reads the note after its copy of the home next pulls the main home's changes. Neither VGS nor the Jarvis package runs that pull, so schedule one yourself, such as an hourly `git pull` of the satellite's home.

## A question from Jarvis main

Spoken approval starts off. Jarvis asks in Slack by default. With spoken approval on in the Jarvis package on both computers, Jarvis Voice can ask about one step of a request you spoke. On Jarvis main the same setting applies to requests you make there. A payment question names the amount, currency and recipient. Jarvis Voice shows the whole question on the card and reads the same words. With ElevenLabs, the question goes to ElevenLabs for speech.

Press Yes or No on the card. To answer by voice, wait until Jarvis finishes speaking. Hold Talk even if you usually tap it. Wait a second, say “yes” or “no” and release Talk. Jarvis records how you answered. Anyone near the microphone could answer. A Yes covers that step alone, and a No ends the question.

Local voice and ElevenLabs support these questions. With OpenAI Realtime or Gemini Live, Jarvis asks in Slack. A question also goes to Slack if it cannot fit on the card or has less than a minute left. If a question is still open and unanswered at its deadline, Jarvis sends it to Slack once.

## Delivery and the answer

When the package delivers the request, Jarvis Voice says it reached Jarvis main. When the package cannot deliver it yet, the request waits in this computer's outbox, and the Jarvis package keeps sending it. Jarvis Voice says the request is queued and not delivered yet, with the cause of the last attempt when the package gives one.

Jarvis on Jarvis main acts on the request under its own rules. Jarvis Voice watches for the answer and delivers it in the conversation: it speaks the answer at the next pause while the conversation is open, or shows a notification that opens the answer in the Console when the conversation ended or voice is muted. Your Slack channel also shows a final answer that arrives more than ten minutes after the request and an answer with a file. [How do requests and decisions reach Jarvis?](https://github.com/vanillagreencom/kendex/blob/main/skills/jarvis/documentation/HIW-messages.md#a-second-machine) explains a second machine from the Jarvis package's side.

## Related pages

- [How does Jarvis Voice work with Jarvis?](HIW-jarvis-voice.md)
- [How does Jarvis start when I sign in?](HIW-startup.md)
- [What leaves my computer when I use Jarvis Voice?](HIW-what-leaves.md)
