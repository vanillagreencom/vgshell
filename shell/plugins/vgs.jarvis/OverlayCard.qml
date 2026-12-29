import QtQuick
import qs.Ui
import "WidgetView.js" as View

// Jarvis's one text box beside the orb (Bubble.qml), drawn whole from its
// content: the plate of the shared glass, its one line nearest the orb and
// its body beyond it, as WidgetView.overlayCard chooses them. The box owns
// every measure of its own: its padding on every side, its gaps and its
// corner are the look's (Appearance.js `plate.card`, `layout.gap`). Its
// (0, 0) is its top-left corner and its size its own: the owner places it.
// It takes its text's width, from both answers side by side for a held
// request to `maxWidth`, where lines wrap, a wrapped text at the width
// where none of its lines ends with one word alone (Fit); a streaming answer
// widens it as its words come and it never narrows while `open` holds. The plate shows
// and goes with `open`, at once; only its lines fade, over the look's
// `lines.fade`, at once at motion scale 0. It draws only: its answers and
// links say what was pressed through its signals.
//
// A held request draws whole: `consentText` is the drawn request, which
// its owner compares with the hold's text before any frame acknowledges
// it (Bubble.approvalWhole); the column, `approvalColumn`, is the box the
// owner checks lies inside its layer.
Item {
    id: box

    required property var look
    // WidgetView.overlayCard's value: { kind, status, mark, body }.
    property var content: View.overlayCard({ state: null })
    // Whether the box shows; while it does its width only grows.
    property bool open: false
    // Whether the orb stands above the box (the top place), so the line
    // nearest the orb is the box's top one.
    property bool atTop: false
    property real maxWidth: look.layout.prompt
    // A screen task's one line may grow past `maxWidth`, up to this, as its
    // text grows with the theme's size: its receiver and Stop key grow with
    // it, and its name gives way only past here.
    property real lineMaxWidth: maxWidth
    // The height the layer leaves the box on the orb's free side, which a
    // long payload scrolls within.
    property real room: 0
    // The held request, or null, its seconds left, and its answers' keys
    // and Confirm's locked reason, "" for none.
    property var hold: null
    property int holdLeft: 0
    readonly property int holdWarning: 10
    // The countdown's step in ms, over which the running-out border moves
    // from one second's length to the next (Bubble's countdown).
    property int holdStep: 1000
    property string cancelKey: ""
    property string confirmKey: ""
    property string unavailableReason: ""
    // A muted answer's words, which stream into the body.
    property string answerText: ""
    // The Stop key a screen task's line names, "" for none.
    property string stopKey: ""

    // Each approval answer draws as a shared button with the look's form.
    // A destructive answer also has its own fill and danger icon.
    component Answer: Button {
        required property var look
        property bool quiet: false
        // The answer's key, on hover and keyboard focus: the
        // shared button draws no key inside it. A locked answer shows its
        // reason instead (Button's disabledReason).
        property string shortcut: ""
        readonly property string hint: shortcut === "" ? "" : "Shortcut: " + shortcut
        Tooltip { text: parent.disabledReason === "" ? parent.hint : "" }
        readonly property var form: quiet ? look.answer.quiet : variant === "danger" ? look.answer.danger : look.answer.tinted
        size: "sm"
        controlHeight: look.answer.height
        paddingX: look.answer.paddingX
        centerContent: true
        radius: look.answer.radius
        restFill: form.fill
        hoverFill: form.hoverFill
        pressedFill: form.pressedFill
        borderColor: look.answer.clear
        textColor: form.ink
        ringColor: look.icon.ring
    }

    // A wrapped text's widths with no line ending on one word alone
    // (WidgetView.balancedWidth): `atWide` at the box's widest, which the
    // box's width reads, and `atNarrow` at the width the box takes, which
    // the text's own width reads, centred in the box. LineBreak.rows
    // writes its metrics' text, so both are set from handlers, not bound.
    component Fit: Item {
        id: fit
        property string text: ""
        property font font
        property real wide: 0
        property real narrow: 0
        // An elided text's lines, past which it keeps its width; 0 for none.
        property int maxRows: 0
        property real atWide: 0
        property real atNarrow: 0
        function balanced(width) {
            return View.balancedWidth(text, width, maxRows, (words, at) => LineBreak.rows(words, at, fitMetrics), line => {
                fitMetrics.text = line;
                return fitMetrics.advanceWidth;
            });
        }
        function refit() {
            atWide = balanced(wide);
            atNarrow = balanced(narrow);
        }
        onTextChanged: refit()
        onWideChanged: atWide = balanced(wide)
        onNarrowChanged: atNarrow = balanced(narrow)
        onMaxRowsChanged: refit()
        Component.onCompleted: refit()
        TextMetrics {
            id: fitMetrics
            font: fit.font
            onFontChanged: fit.refit()
        }
    }

    signal cancelled()
    signal confirmed()
    signal alwaysToggled(bool checked)
    signal pageActivated(string page, string tab)
    // The microphone line's link, which may name the Sound page.
    signal inputPageActivated(string page, string tab)
    // A right click on the box, at AT in the box's coordinates: its owner
    // opens the Jarvis menu there.
    signal menuRequested(point at)

    readonly property real padding: look.plate.card.paddingY
    // A screen task's line: its receiver's mark and the Stop key follow the
    // name, which alone gives way. Each reads the content, never another
    // item's visible, which reads false under a hidden parent.
    readonly property bool stopShown: content.kind === "screen" && stopKey !== ""
    readonly property bool markShown: content.mark !== "" || stopShown
    readonly property real statusHeight: open && content.status !== "" ? statusRow.height : 0
    readonly property real bodyHeight: {
        switch (content.body.kind) {
        case "question": return approvalText.measuredHeight;
        case "action": return faultAction.height;
        case "input": return silenceLine.height;
        // An open answer box keeps one line's height while it waits for
        // its first word, so it never drops below a line and grows back.
        default: return Math.max(heardLine.opacity > 0 && heardLine.text !== "" ? heardLine.height : 0, wordsExtent(words),
            open && content.body.kind === "answer" ? words.lineBox : 0);
        }
    }
    readonly property real between: statusHeight > 0 && bodyHeight > 0 ? look.layout.gap : 0
    // A line alone stands with its capitals on the box's middle, so the air
    // above and below its drawn letters is even; with a body it keeps the
    // padding from the edge nearest the orb.
    readonly property real statusTop: bodyHeight === 0 ? Math.round(height / 2 - statusLine.y - statusLine.capCentre)
        : atTop ? padding : height - padding - statusHeight
    readonly property real bodyTop: atTop ? padding + statusHeight + between : padding
    // The body's lines stand so the air from the box's edge to their first
    // capitals equals the air from their last baseline to the other edge,
    // one line or more: a body line box holds more under its baseline than
    // over its capitals, so the body moves down by half the difference,
    // one reading of the body's font
    // (Label.capTop, baselineOffset, lineBox), at any text size. A held
    // request's column keeps its form.
    readonly property real inkShift: Math.round((heardLine.lineBox - heardLine.baselineOffset - heardLine.capTop()) / 2)
    // The text's width: its widest line, a streaming answer's as its words
    // come, at most `maxWidth`, or `lineMaxWidth` for a screen task's line,
    // held while the box shows. The held width keeps the current kind's
    // limit, so a screen line's wider width never outlasts its task.
    readonly property real contentNatural: Math.min(content.kind === "screen" ? lineMaxWidth : maxWidth, Math.ceil(Math.max(
        content.status !== "" ? statusRow.implicitWidth : 0,
        content.body.kind === "heard" ? Math.min(heardMetrics.advanceWidth, heardFit.atWide) : 0,
        content.body.kind === "answer" ? Math.min(answerMetrics.advanceWidth, answerFit.atWide) : 0,
        content.body.kind === "input" ? Math.min(silenceLine.implicitWidth, silenceFit.atWide) : 0,
        content.body.kind === "action" ? Math.min(faultAction.implicitWidth, faultFit.atWide) : 0)))
    property real contentHeld: 0
    readonly property real contentWidth: Math.min(content.kind === "screen" ? lineMaxWidth : maxWidth, Math.max(contentHeld, contentNatural))
    onContentNaturalChanged: if (open && contentNatural > contentHeld) contentHeld = contentNatural
    onOpenChanged: {
        contentHeld = open ? contentNatural : 0;
        if (!open) stood = false;
    }
    // Whether the box has text to draw: an answer opens with its first
    // word, not before. `drawn` is what its owner shows: an open box with
    // text, or a box that already stood with text and now waits for an
    // answer's first word, which keeps its place and its line (bodyHeight)
    // rather than close and open again.
    readonly property bool waitsForWord: content.body.kind === "answer" && content.status === "" && words.count === 0
    readonly property bool hasText: open && !waitsForWord
    property bool stood: false
    onHasTextChanged: if (hasText) stood = true
    Component.onCompleted: if (hasText) stood = true
    readonly property bool drawn: open && (hasText || stood)

    // What its owner reads: the drawn request and its column, the lines that
    // take the pointer, the answers, and whether the answer's words caught up.
    readonly property string consentText: approvalText.text
    readonly property Item approvalColumn: approvalText
    readonly property real paintOutset: plate.paintOutset
    readonly property var textItems: [statusLine, skydiveMark, heardLine, words, silenceLine, faultAction, question, questionMore, fullPath, scopeLine, noteLine, payloadArea]
    readonly property var answerItems: approvalText.visible ? [cancel, confirm].concat(alwaysRow.visible ? [alwaysRow] : [],
        detailsToggle.visible ? [detailsToggle] : []) : []
    readonly property bool wordsSettled: words.settled
    readonly property Item wordsItem: words

    width: (hold !== null ? approvalText.width : contentWidth) + 2 * look.plate.card.paddingX
    height: 2 * padding + statusHeight + between + bodyHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: [content.status, content.mark === "" ? "" : skydiveMark.Accessible.name, stopShown ? stopHint.text : "",
        content.body.kind === "question" ? approvalText.text : content.body.text].filter(part => part !== "").join(". ")

    // Count each row and the gap that follows it. A whole column drops the
    // last gap, and the payload budget uses it for the inserted payload.
    // Qt 6.12.1 can defer its polish when child visibility changes below a
    // hidden ancestor (qquickpositioners.cpp), so the sizes come from the
    // rows themselves.
    function columnExtent(rows, gap) {
        let extent = 0;
        for (const row of rows) {
            if (row === null || row.width <= 0 || row.height <= 0) continue;
            extent += row.height;
            extent += gap;
        }
        return extent;
    }
    // The height Jarvis's words take: the lines they show, less the lift
    // still to come at the bottom place, so the box's far edge follows a new
    // line up as it lifts the others.
    function wordsExtent(item) {
        if (item.count === 0 || item.opacity === 0) return 0;
        return item.shownHeight - (item.lineCount <= item.window ? item.lift : 0);
    }

    // The lines fade in over the look's `lines.fade` each time the box
    // opens or its line changes.
    property real lineFade: 0
    readonly property string lineKey: open ? content.status + "\n" + content.mark : ""
    onLineKeyChanged: {
        lineFadeIn.stop();
        lineFade = 0;
        if (lineKey !== "") lineFadeIn.start();
    }
    NumberAnimation { id: lineFadeIn; target: box; property: "lineFade"; from: 0; to: 1; duration: box.look.lines.fade }
    // His whole words' one-line width. The label draws their tail, which
    // follows the label's width, so the box's width never reads the label
    // back: that read looped through the tail and left the label laid out
    // on one line.
    TextMetrics {
        id: heardMetrics
        font: heardLine.font
        text: heardLine.whole
    }
    TextMetrics {
        id: answerMetrics
        font: heardLine.font
        text: box.content.body.kind === "answer" ? box.answerText : ""
    }
    // The answer's lines break at its widest; while a caption grows the
    // box only widens, so its lines never break again mid-answer.
    Fit {
        id: answerFit
        text: answerMetrics.text.trim().split(/\s+/).join(" ")
        font: heardLine.font
        wide: box.maxWidth
    }
    // His words past the box's lines: their last lines, led by an
    // ellipsis (WidgetView.tailText), set from handlers as Fit's widths are.
    Item {
        id: heardTail
        property string shown: ""
        readonly property string whole: heardLine.whole
        readonly property real limit: heardLine.width
        readonly property int lines: box.look.words.lines
        function refit() {
            shown = View.tailText(whole, limit, lines, (words, at) => LineBreak.rows(words, at, tailMetrics));
        }
        onWholeChanged: refit()
        onLimitChanged: refit()
        onLinesChanged: refit()
        Component.onCompleted: refit()
        TextMetrics {
            id: tailMetrics
            font: heardLine.font
            onFontChanged: heardTail.refit()
        }
    }
    Fit {
        id: heardFit
        text: heardLine.whole
        font: heardLine.font
        wide: box.maxWidth
        narrow: box.contentWidth
        maxRows: box.look.words.lines
    }
    Fit {
        id: silenceFit
        text: box.content.body.kind === "input" ? silenceLine.drawn : ""
        font: silenceLine.labelItem.font
        wide: box.maxWidth
        narrow: box.contentWidth
    }
    Fit {
        id: faultFit
        text: box.content.body.kind === "action" ? faultAction.drawn : ""
        font: faultAction.labelItem.font
        wide: box.maxWidth
        narrow: box.contentWidth
    }

    // The plate, whole at once; its width moves over the look's
    // `lines.fade` when the box's state changes, never with a word.
    GlassSurface {
        id: plate
        objectName: "textCard"
        height: parent.height
        width: parent.width
        Behavior on width {
            enabled: box.open && box.hold === null
            NumberAnimation { duration: box.look.lines.fade }
        }
        x: (parent.width - width) / 2
        surface: "jarvis"
        paced: true
        standard: ({ background: box.look.plate.card.base, border: box.look.plate.card.border, radius: box.look.plate.card.radius })
    }

    // The held request's last ten seconds: the card's own bottom border
    // runs out in the theme's accent, from the left inside edge, its
    // length the share of the ten seconds left. It is the card's outline,
    // drawn at twice the glass rim's width (Glass.js `rim.width`, the
    // plate's own edge, which the plate's glass look holds with glass on
    // or off) so it reads as the border and not an underline, and clipped
    // to the band under the corners, so
    // it follows the card's corners and its Square shape. The countdown
    // drives it, one second's length to the next over `holdStep`; at motion
    // scale 0 it does not run and the number counts alone.
    // The room a held request's title leaves on each side for the seconds'
    // number: its widest count and the gap between lines.
    readonly property real cornerRoom: hold === null ? 0 : Math.ceil(countMetrics.advanceWidth) + look.layout.gap
    TextMetrics {
        id: countMetrics
        font: timeLeft.font
        text: box.holdWarning + " s"
    }
    readonly property real runOutShare: Math.min(1, Math.max(0, holdLeft / holdWarning))
    // The plate's glass look (GlassSurface `look`), not this box's look.
    readonly property var plateGlass: plate.look
    readonly property real runOutWidth: 2 * plateGlass.rim.width
    Item {
        id: runOut
        objectName: "timeRunOut"
        readonly property real band: Math.max(plate.corner, box.runOutWidth)
        visible: box.hold !== null && box.open && box.holdLeft > 0 && box.holdLeft <= box.holdWarning && box.look.motion.scale > 0
        x: plate.x
        y: box.height - band
        width: plate.width * box.runOutShare
        height: band
        clip: true
        Behavior on width {
            enabled: runOut.visible
            NumberAnimation { duration: box.holdStep }
        }
        Rectangle {
            objectName: "timeRunOutLine"
            y: runOut.band - box.height
            width: plate.width
            height: box.height
            radius: plate.corner
            color: "transparent"
            border.width: box.runOutWidth
            border.color: box.look.palette.accent
        }
    }

    // A right click anywhere on the box. A pointer handler takes only the
    // points inside its parent's bounds (Qt Quick TapHandler), and the box
    // stands outside the overlay's own box, so the box holds its own.
    // pointer-cursor-exempt: a right click on Jarvis's text, which shows no control
    // keyboard-path: voice mute and Stop have shortcuts; the bar widget's menu holds the same system microphone action
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => box.menuRequested(eventPoint.position)
    }

    // Every line stands inside the plate as its width moves: the box
    // takes its new width at once, the plate over the look's
    // `lines.fade`, and nothing the box holds draws past the plate's
    // border. The plate stays outside, so its outset still draws.
    Item {
        id: contentClip
        objectName: "cardContent"
        x: plate.x
        width: plate.width
        height: box.height
        clip: true
        Item {
            x: -contentClip.x
            width: box.width
            height: box.height

            // The held request's last ten seconds: a small count beside the
            // title's first line.
            Label {
                id: timeLeft
                objectName: "timeLeft"
                visible: box.hold !== null && box.open && box.holdLeft > 0 && box.holdLeft <= box.holdWarning
                // At the column's right edge, its capitals level with the
                // title's first line, in the room the title keeps free on
                // each side of a held request from the start (cornerRoom), so
                // it stands whole inside the card at every text size and
                // moves no line when it comes.
                x: approvalText.x + approvalText.width - width
                y: Math.round(approvalText.y + question.y + question.capCentre - capCentre)
                role: "hint"
                color: box.look.ink.path
                text: box.holdLeft + " s"
                textFormat: Text.PlainText
                Accessible.name: box.holdLeft + " seconds left to answer"
            }

            // The status line, centred, in the card's one ink at the value
            // role's size, in sentence case: the label role draws capitals
            // (Tokens.js TEXT.label). A shared screen's line never wraps: its
            // task's name gives way, cut short at its end, before the
            // screen's receiver and the Stop key that follow it.
            Row {
                id: statusRow
                objectName: "statusRow"
                readonly property bool screen: box.content.kind === "screen"
                visible: box.open && box.content.status !== ""
                opacity: box.lineFade
                x: Math.round(box.width / 2 - width / 2)
                y: box.statusTop
                spacing: box.look.mark.lead
                Label {
                    id: statusLine
                    objectName: "statusLine"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, (statusRow.screen ? box.lineMaxWidth : box.maxWidth)
                        - (box.markShown ? markRow.implicitWidth + statusRow.spacing : 0))
                    role: "value"
                    color: box.look.ink.state
                    text: box.content.status
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: statusRow.screen ? Text.NoWrap : Text.Wrap
                    elide: statusRow.screen ? Text.ElideRight : Text.ElideNone
                }
                Row {
                    id: markRow
                    objectName: "markRow"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: box.markShown
                    spacing: box.look.mark.lead
                    Row {
                        id: skydiveMark
                        objectName: "skydiveMark"
                        visible: box.content.mark !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: box.look.mark.gap
                        Accessible.role: Accessible.StaticText
                        Accessible.name: "Your screen is shared with " + box.content.mark
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "screen-share"
                            size: box.look.mark.icon
                            color: box.look.ink.state
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "value"
                            color: box.look.ink.state
                            text: box.content.mark
                            textFormat: Text.PlainText
                        }
                        HoverHandler {}
                        Tooltip { text: skydiveMark.Accessible.name }
                    }
                    // Skydive's Stop: the Stop key, since the overlay takes no
                    // pointer while Skydive works.
                    Label {
                        id: stopHint
                        objectName: "stopHint"
                        visible: box.stopShown
                        anchors.verticalCenter: parent.verticalCenter
                        role: "value"
                        color: box.look.ink.state
                        text: "Stop " + box.stopKey
                        textFormat: Text.PlainText
                    }
                }
            }

            // The user's words until the answer starts; the answer's words
            // take their place in one cross-fade.
            Label {
                id: heardLine
                objectName: "heardLine"
                x: box.width / 2 - width / 2
                y: (box.atTop ? box.bodyTop : box.bodyTop + box.bodyHeight - height) + box.inkShift
                width: Math.min(box.contentWidth, heardFit.atNarrow)
                role: "body"
                color: box.look.ink.words
                // His words whole; the label draws their last lines (heardTail).
                readonly property string whole: box.content.body.kind === "heard" ? box.content.body.text : heldText
                // The words that fade out, kept while they go.
                property string heldText: ""
                onWholeChanged: if (box.content.body.kind === "heard") heldText = whole
                text: heardTail.shown
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                // The tail breaks at spaces as LineBreak.rows does, and Qt's wrap
                // fills a line at least as far, so it takes at most these lines;
                // a word wider than the box, which Qt breaks within, ends in an
                // ellipsis rather than run past them
                // (https://doc.qt.io/qt-6/qml-qtquick-text.html#elide-prop).
                maximumLineCount: box.look.words.lines
                elide: Text.ElideRight
                // A held request takes the body at once: no fading word stands
                // over a frame that may acknowledge it.
                visible: box.open && box.hold === null && opacity > 0 && text !== ""
                opacity: box.content.body.kind === "heard" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: box.look.lines.fade } }
            }

            // Jarvis's words while its voice is muted, the newest line
            // nearest the orb's side of the body.
            Words {
                id: words
                objectName: "answerWords"
                window: box.look.words.lines
                stepDuration: box.look.words.step
                fadeDuration: box.look.words.fade
                liftDuration: box.atTop ? 0 : box.look.words.lift
                newestInk: box.look.ink.words
                olderInk: box.look.ink.words
                newestOpacity: box.look.words.newest
                middleOpacity: box.look.words.middle
                oldestOpacity: box.look.words.oldest
                x: box.width / 2 - width / 2
                y: (box.atTop ? box.bodyTop + box.wordsExtent(words) - height : box.bodyTop + box.bodyHeight - height) + box.inkShift
                width: box.contentWidth
                height: implicitHeight
                text: box.answerText
                opacity: box.open && box.content.body.kind === "answer" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: box.look.lines.fade } }
            }

            // What keeps the microphone from hearing, with its link to Sound.
            LinkText {
                id: silenceLine
                // The overlay takes no keys (D026), so its link draws no ring and
                // keeps no gap before its words (LinkText `ringless`).
                activeFocusOnTab: false
                x: box.width / 2 - width / 2
                y: box.bodyTop + box.inkShift
                width: Math.min(box.contentWidth, silenceFit.atNarrow)
                visible: box.open && box.content.body.kind === "input"
                opacity: box.lineFade
                role: "body"
                color: box.look.ink.action
                linkColor: box.look.ink.link
                text: box.content.body.kind === "input" ? box.content.body.text : ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                onPageActivated: (page, tab) => box.inputPageActivated(page, tab)
            }

            // A fault's step, its page reference drawn as a link that opens
            // the page (design-system.md § Copy): the card's one action.
            LinkText {
                id: faultAction
                // The overlay takes no keys (D026), so its link draws no ring and
                // keeps no gap before its words (LinkText `ringless`).
                activeFocusOnTab: false
                x: box.width / 2 - width / 2
                y: box.bodyTop + box.inkShift
                width: Math.min(box.contentWidth, faultFit.atNarrow)
                visible: box.open && box.content.body.kind === "action"
                opacity: box.lineFade
                role: "body"
                color: box.look.ink.action
                linkColor: box.look.ink.link
                text: box.content.body.kind === "action" ? box.content.body.text : ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                onPageActivated: (page, tab) => box.pageActivated(page, tab)
            }

            // The held request's wrapped lines (Fit).
            Fit {
                id: questionFit
                text: approvalText.nameShort ? "" : question.text
                font: question.font
                wide: box.maxWidth - 2 * box.cornerRoom
                narrow: approvalText.width - 2 * box.cornerRoom
            }
            Fit {
                id: moreFit
                text: approvalText.hasMore ? questionMore.text : ""
                font: questionMore.font
                wide: box.maxWidth
                narrow: approvalText.width
            }
            Fit {
                id: scopeFit
                text: scopeLine.text
                font: scopeLine.font
                wide: box.maxWidth
                narrow: approvalText.width
            }
            Fit {
                id: noteFit
                text: noteLine.text
                font: noteLine.font
                wide: box.maxWidth
                narrow: approvalText.width
            }
            Fit {
                id: detailsFit
                text: approvalText.detailsOpen ? detailsText.text : ""
                font: detailsText.font
                wide: box.maxWidth
                narrow: approvalText.width
            }
            Column {
                id: approvalText
                readonly property bool pathShown: fullPath.text !== ""
                // A file's title stays one line, its name shortened in its middle,
                // since the whole path stands under it.
                readonly property bool nameShort: pathShown && prompt !== null && prompt.filePrompt
                readonly property bool payloadShown: payload.text !== ""
                readonly property bool alwaysShown: box.hold !== null && box.hold.grantable === true
                // The question runs past its first line, as a screen task's or a
                // command's does.
                readonly property bool hasMore: prompt !== null && prompt.question.indexOf("\n") !== -1
                // What Always allow saves where the card does not say it, as any
                // command in a folder, any text written to a file or a release's
                // recipients: the key's line (D139). A delete's and a move's line
                // repeat their title and path line (Policy.js `standing`).
                // Why Confirm takes no answer now, which the user must see without
                // a pointer on it: a refused spoken Yes on a physical request, or
                // the reason Confirm is locked.
                readonly property string note: box.hold === null ? "" : box.hold.pressNeeded === true ? "Use the button or shortcut to approve."
                    : box.unavailableReason
                readonly property bool pathSays: prompt !== null && prompt.filePrompt && box.hold !== null
                    && (box.hold.tool === "files.delete" || box.hold.tool === "files.move")
                readonly property string scope: box.hold === null || prompt === null || pathSays
                    || typeof box.hold.label !== "string" || box.hold.label === ""
                    || prompt.question.indexOf(box.hold.label) !== -1 ? "" : box.hold.label
                // A screen task's whole text, which More opens under the
                // question; the question alone is the consent text, so the
                // details neither count toward nor gate the acknowledgement. A
                // tainted turn's question already holds them (ToolRouter.js), so
                // there More has nothing more to open.
                readonly property string details: box.hold === null || typeof box.hold.details !== "string"
                    || prompt === null || prompt.question.indexOf(box.hold.details) !== -1 ? "" : box.hold.details
                property var detailsOpenFor: null
                readonly property bool detailsOpen: details !== "" && box.hold !== null && detailsOpenFor === box.hold.id
                readonly property var leading: [question, approvalText.hasMore ? questionMore : null, pathShown ? fullPath : null,
                    scope !== "" ? scopeLine : null, note !== "" ? noteLine : null, details !== "" ? detailsToggle : null, detailsOpen ? detailsText : null]
                readonly property var trailing: [alwaysShown ? alwaysRow : null, answerButtons]
                // The column's own width: its widest line, at least both
                // answers side by side, at most the look's prompt width.
                readonly property real natural: Math.min(box.maxWidth, Math.max(
                    2 * Math.max(cancel.implicitWidth, confirm.implicitWidth) + answerButtons.spacing,
                    Math.min(question.implicitWidth, questionFit.atWide) + 2 * box.cornerRoom, approvalText.hasMore ? Math.min(questionMore.implicitWidth, moreFit.atWide) : 0,
                    pathShown ? fullPath.implicitWidth : 0, scope !== "" ? Math.min(scopeLine.implicitWidth, scopeFit.atWide) : 0,
                    note !== "" ? Math.min(noteLine.implicitWidth, noteFit.atWide) : 0,
                    payloadShown ? payload.implicitWidth + payloadArea.rightInset * 2 : 0,
                    detailsOpen ? Math.min(detailsText.implicitWidth, detailsFit.atWide) : 0, alwaysShown ? alwaysContent.implicitWidth : 0))
                readonly property real measuredHeight: Math.max(0, box.columnExtent(leading.concat(
                    [payloadShown ? payloadArea : null], trailing), spacing) - spacing)
                x: box.width / 2 - width / 2
                y: box.bodyTop
                width: Math.ceil(natural)
                visible: box.hold !== null
                spacing: box.look.layout.gap
                readonly property var prompt: View.approvalPrompt(box.hold)
                // Recombine the actual drawn labels for the existing frame
                // identity check; a missing path or detail cannot acknowledge.
                readonly property string text: height < measuredHeight ? "" : question.text
                    + (approvalText.hasMore ? "\n" + questionMore.text : "") + (prompt !== null && prompt.filePrompt ? "\n" + (fullPath.visible ? fullPath.text : "")
                    + (prompt.detail ? "\n" + (payload.visible ? payload.text : "") : "") : "")
                // The question's first line is the card's title; at most one
                // muted line follows: its further lines, as a screen task's
                // sentence, a file's path, or what the yes covers.
                Label {
                    id: question
                    x: (parent.width - width) / 2
                    width: Math.min(parent.width - 2 * box.cornerRoom, questionFit.atNarrow)
                    role: "bodyStrong"
                    color: box.look.ink.question
                    text: approvalText.prompt === null ? "" : approvalText.prompt.question.split("\n")[0]
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    // The elide keeps `text` whole, which the consent check reads
                    // (https://doc.qt.io/qt-6/qml-qtquick-text.html#truncated-prop).
                    wrapMode: approvalText.nameShort ? Text.NoWrap : Text.Wrap
                    elide: approvalText.nameShort ? Text.ElideMiddle : Text.ElideNone
                }
                Label {
                    id: questionMore
                    x: (parent.width - width) / 2
                    width: Math.min(parent.width, moreFit.atNarrow)
                    visible: approvalText.hasMore
                    role: "hint"
                    color: box.look.ink.question
                    text: approvalText.prompt === null ? "" : approvalText.prompt.question.split("\n").slice(1).join("\n")
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                // More opens the screen task's whole text in the card, which
                // grows away from the orb; Less folds it again.
                LinkText {
                    id: detailsToggle
                    objectName: "requestMore"
                    x: (parent.width - width) / 2
                    width: Math.min(implicitWidth, parent.width)
                    visible: approvalText.details !== ""
                    // A quiet link, at the muted line's size and ink.
                    role: "hint"
                    color: box.look.ink.path
                    linkColor: box.look.ink.path
                    text: approvalText.detailsOpen ? "Less" : "More"
                    link: text
                    onActivated: approvalText.detailsOpenFor = approvalText.detailsOpen || box.hold === null ? null : box.hold.id
                }
                Label {
                    id: detailsText
                    objectName: "requestDetails"
                    x: (parent.width - width) / 2
                    width: Math.min(parent.width, detailsFit.atNarrow)
                    visible: approvalText.detailsOpen
                    role: "body"
                    color: box.look.ink.payload
                    text: approvalText.details
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                Label {
                    id: fullPath
                    width: parent.width
                    visible: approvalText.pathShown
                    role: "hint"
                    color: box.look.ink.path
                    text: approvalText.prompt === null ? "" : approvalText.prompt.path
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                Label {
                    id: scopeLine
                    objectName: "requestScope"
                    x: (parent.width - width) / 2
                    width: Math.min(parent.width, scopeFit.atNarrow)
                    visible: approvalText.scope !== ""
                    role: "hint"
                    color: box.look.ink.path
                    text: approvalText.scope
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                Label {
                    id: noteLine
                    objectName: "requestNote"
                    x: (parent.width - width) / 2
                    width: Math.min(parent.width, noteFit.atNarrow)
                    visible: approvalText.note !== ""
                    role: "hint"
                    color: box.look.ink.path
                    text: approvalText.note
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                // The payload, whole while it fits the room the layer leaves it
                // on the orb's free side, beside the column's other lines and
                // the answers, so a keyboard user, whom this passive layer gives
                // no keys (D026), reads every line Confirm confirms. A payload
                // past that room scrolls in the larger of the room and the look's
                // `layout.payload`, keeping the answers on the screen; it takes
                // the wheel and a touchpad swipe while the overlay takes the
                // pointer. On a layer shorter than that floor the column leaves
                // the layer, and `approvalWhole` holds the request unanswered.
                ScrollArea {
                    id: payloadArea
                    // The card's other lines and gaps: Column lays out only an
                    // item that is visible and whose width and height are not 0, with
                    // one spacing between each two it lays out
                    // (https://doc.qt.io/qt-6/qml-qtquick-column.html).
                    readonly property real room: box.room - 2 * box.padding - box.statusHeight - box.look.layout.gap
                        - box.columnExtent(approvalText.leading.concat(approvalText.trailing), approvalText.spacing)
                    width: parent.width
                    height: Math.min(payload.implicitHeight, Math.max(box.look.layout.payload, Math.floor(room)))
                    // The payload's own text, not its visible, which reads false
                    // while this area hides it
                    // (https://doc.qt.io/qt-6/qml-qtquick-item.html#visible-prop).
                    visible: approvalText.payloadShown
                    Label {
                        id: payload
                        width: parent.width
                        // The area keeps its bar's inset on the right; the same
                        // inset on the left centres the lines on the column.
                        leftPadding: payloadArea.rightInset
                        visible: text !== ""
                        role: "body"
                        color: box.look.ink.payload
                        text: approvalText.prompt === null ? "" : approvalText.prompt.payload
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }
                // Always allow: checked with a Yes, the daemon saves the
                // request's key, and that kind of request asks no more in any
                // turn: a physical step, a tainted turn's request, an external
                // one and a release alike (D139). The title and its line above
                // say what it covers (approvalText.scope), so the box says
                // Always allow alone. A hold without a savable key shows no box.
                Item {
                    id: alwaysRow
                    objectName: "alwaysAllow"
                    readonly property bool checked: box.hold !== null && box.hold.always === true
                    width: parent.width
                    height: alwaysContent.height
                    visible: approvalText.alwaysShown
                    Row {
                        id: alwaysContent
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: box.look.always.gap
                        // The box stands on the label's capital centre, where the eye
                        // reads the line's middle, not on its taller line box.
                        Rectangle {
                            y: Math.round(alwaysLabel.capCentre - height / 2)
                            width: box.look.always.box
                            height: width
                            radius: box.look.always.radius
                            color: alwaysRow.checked ? box.look.always.fill : box.look.answer.clear
                            border.width: alwaysRow.checked ? 0 : box.look.always.line
                            border.color: box.look.always.border
                            Icon {
                                anchors.centerIn: parent
                                name: "check"
                                size: box.look.always.check
                                color: box.look.always.mark
                                visible: alwaysRow.checked
                            }
                        }
                        Label {
                            id: alwaysLabel
                            width: Math.min(implicitWidth, alwaysRow.width - box.look.always.box - alwaysContent.spacing)
                            role: "hint"
                            color: box.look.ink.path
                            text: "Always allow"
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                        }
                    }
                    PointerCursor {}
                    // keyboard-path: the Always allow Jarvis shortcut answers Yes with the box checked
                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        onTapped: box.alwaysToggled(!alwaysRow.checked)
                    }
                }
                Row {
                    id: answerButtons
                    width: parent.width
                    topPadding: box.look.answer.gap
                    spacing: box.look.answer.gap
                    // keyboard-path: the effective Confirm and Stop shortcuts.
                    Answer {
                        id: cancel
                        look: box.look
                        shortcut: box.cancelKey
                        variant: "ghost"
                        quiet: true
                        width: (answerButtons.width - answerButtons.spacing) / 2
                        text: box.hold !== null && box.hold.purpose === "release" ? "No" : "Cancel"
                        onClicked: box.cancelled()
                    }
                    Answer {
                        id: confirm
                        look: box.look
                        shortcut: box.confirmKey
                        variant: box.hold !== null && box.hold.destructive ? "danger" : "secondary"
                        iconName: variant === "danger" ? "circle-alert" : ""
                        width: (answerButtons.width - answerButtons.spacing) / 2
                        text: box.hold === null ? "" : box.hold.purpose === "release" ? "Yes" : box.hold.verb
                        disabledReason: box.unavailableReason
                        onClicked: box.confirmed()
                    }
                }
            }
        }
    }
}
