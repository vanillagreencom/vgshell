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
// widens it as its words come and it never narrows while that text shows;
// each new text takes its own width. A
// box shows only with text: it opens at its full size and fades in whole,
// plate and words together, over the look's `lines.fade` (at once at
// motion scale 0 and for a held request), and goes at once when its text
// goes. Between two texts it keeps the one it draws until the next can
// draw (`face`), then swaps at once. It draws only: its answers and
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
    // Whether the box shows.
    property bool open: false
    // Whether the orb stands above the box (the top place), so the line
    // nearest the orb is the box's top one.
    property bool atTop: false
    property real maxWidth: look.layout.prompt
    // A screen task's one line may grow past `maxWidth`, up to this, as its
    // text grows with the theme's size, and its name gives way only past
    // here.
    property real lineMaxWidth: maxWidth
    // The height the layer leaves the box on the orb's free side, which a
    // long payload scrolls within.
    property real room: 0
    // The held request, or null, its seconds left, and Confirm's locked
    // reason, "" for none.
    property var hold: null
    readonly property bool ownerQuestion: hold !== null && hold.purpose === "question"
    property bool answerReady: true
    property int holdLeft: 0
    readonly property int holdWarning: 10
    // The countdown's step in ms, over which the running-out border moves
    // from one second's length to the next (Bubble's countdown).
    property int holdStep: 1000
    property string unavailableReason: ""
    // A muted answer's words, which stream into the body.
    property string answerText: ""
    property var displayAnswer: null

    // Each approval answer draws as a shared button with the look's form.
    // A destructive answer also has its own fill and danger icon.
    // keyboard-path: the service's Confirm and Deny shortcuts answer the displayed card.
    component Answer: Button {
        required property var look
        property bool quiet: false
        // The shared button survives a new hold. A release must answer the
        // question under the press. The passive overlay takes no keyboard.
        // https://doc.qt.io/qt-6/qml-qtquick-controls-abstractbutton.html#pressed-signal
        property string pressedId: ""
        enabled: !box.ownerQuestion || box.answerReady
        focusPolicy: Qt.NoFocus
        onPressed: pressedId = box.ownerQuestion ? box.hold.id : ""
        onCanceled: pressedId = ""
        function takePress() {
            const id = pressedId;
            pressedId = "";
            return box.ownerQuestion ? box.answerReady && id === box.hold.id : id === "";
        }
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
    // Skydive's mark, the shared screen's icon alone (Appearance.js
    // `mark.place`): on the border, or before the task's name, which alone
    // gives way. Each reads the face, never another item's visible, which
    // reads false under a hidden parent.
    readonly property bool markOnBorder: face.mark !== "" && look.mark.place === "border"
    readonly property bool markShown: face.mark !== "" && !markOnBorder
    readonly property real statusHeight: open && face.status !== "" ? statusRow.height : 0
    // The status line's width from its own parts, as its Rows lay them
    // out: a Row sizes itself only at its polish (qquickpositioners.cpp),
    // after the turn that opens the box, so a width read from it there
    // would move the plate as the box opens.
    readonly property real markWidth: markShown ? look.mark.icon : 0
    readonly property real statusWidth: statusLine.width + (markShown ? look.mark.gap + markWidth : 0)
    readonly property real bodyHeight: {
        switch (face.body.kind) {
        case "question": return approvalText.measuredHeight;
        case "action": return faultAction.height;
        case "input": return silenceLine.height;
        // An answer keeps one line's height while its first word comes, so
        // its box opens at that height and its owner's bounds hold it.
        default: return Math.max(face.body.kind === "heard" && heardLine.text !== "" ? heardLine.height : 0, wordsExtent(words),
            open && face.body.kind === "answer" ? words.lineBox : 0);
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
    // held while one text shows. The held width keeps the current kind's
    // limit, so a screen line's wider width never outlasts its task.
    readonly property real contentNatural: Math.min(face.kind === "screen" ? lineMaxWidth : maxWidth, Math.ceil(Math.max(
        face.status !== "" ? statusWidth : 0,
        face.body.kind === "heard" ? Math.min(heardMetrics.advanceWidth, heardFit.atWide) : 0,
        face.body.kind === "answer" ? Math.min(answerMetrics.advanceWidth, answerFit.atWide) : 0,
        face.body.kind === "input" ? Math.min(silenceLine.implicitWidth, silenceFit.atWide) : 0,
        face.body.kind === "action" ? Math.min(faultAction.implicitWidth, faultFit.atWide) : 0)))
    property real contentHeld: 0
    readonly property real contentWidth: Math.min(face.kind === "screen" ? lineMaxWidth : maxWidth, Math.max(contentHeld, contentNatural))
    // One text is one shape of one turn's card (WidgetView.cardShape): its
    // width only grows while its words come, and each new text, as the
    // state's name after an answer, takes its own width. The hold starts
    // empty and takes the new text's width once the engine is back in the
    // event loop (Qt.callLater), after every binding the change moved, so a
    // measure read before its own text took the change, as the status
    // line's last task name, is never held.
    readonly property string textKey: View.cardShape(face) + "\n" + face.key
    property bool holding: false
    function startHold() {
        holding = open;
        contentHeld = open ? contentNatural : 0;
    }
    function releaseHold() {
        holding = false;
        contentHeld = 0;
        Qt.callLater(startHold);
    }
    onContentNaturalChanged: if (holding && contentNatural > contentHeld) contentHeld = contentNatural
    onOpenChanged: releaseHold()
    onTextKeyChanged: releaseHold()
    // Whether the content's text cannot draw yet: an answer's, until its
    // first word draws at an opacity above none (Words `inked`).
    readonly property bool waitsForWord: content.body.kind === "answer" && content.status === "" && !words.inked
    // What the box draws: the content, except that while the content waits
    // for its first word a box that draws text keeps that text, so no frame
    // between two texts draws the box empty. A held request's column reads
    // `hold`, which ends with the request, so its face draws nothing after
    // it and the box goes until the answer's first word.
    property var face: View.overlayCard({ state: null })
    readonly property bool faceText: face.kind === "hold" ? hold !== null
        : face.body.kind === "answer" && face.status === "" ? words.inked
        : face.kind !== "none"
    function takeContent() { if (!waitsForWord || !faceText) face = content; }
    onContentChanged: takeContent()
    onWaitsForWordChanged: takeContent()
    Component.onCompleted: {
        takeContent();
        releaseHold();
    }
    // What its owner shows: an open box with text to draw. A box goes the
    // moment its text goes, as a muted answer's words at the linger's end.
    readonly property bool drawn: open && faceText
    // A box that opens fades in whole, plate and words together, so no frame
    // draws its border without its words. A held request draws whole at
    // once, which its acknowledgement reads (Bubble.approvalWhole).
    property real openFade: 1
    opacity: hold !== null ? 1 : openFade
    // The plate's width moves only between two texts of a box that already
    // draws, never as it opens, which shows it at its full width with its
    // words whole. It may move from the turn after the box first draws
    // (Qt.callLater), after every write of the turn that opened it.
    property bool widthMoves: false
    function letWidthMove() { widthMoves = drawn; }
    onDrawnChanged: {
        widthMoves = false;
        boxFadeIn.stop();
        if (!drawn) return;
        Qt.callLater(letWidthMove);
        openFade = look.lines.fade > 0 ? 0 : 1;
        if (look.lines.fade > 0) boxFadeIn.start();
    }
    NumberAnimation { id: boxFadeIn; target: box; property: "openFade"; from: 0; to: 1; duration: box.look.lines.fade }

    // What its owner reads: the drawn request and its column, the lines that
    // take the pointer, the answers, and whether the answer's words caught up.
    readonly property string consentText: approvalText.text
    readonly property Item approvalColumn: approvalText
    // The plate's own outset, or the half of the mark's disc that stands
    // past the border.
    readonly property real paintOutset: Math.max(plate.paintOutset, markOnBorder ? Math.ceil(skydiveMark.height / 2) : 0)
    readonly property var textItems: [statusLine, heardLine, words, silenceLine, faultAction, question, questionMore, fullPath, scopeLine, noteLine, payloadArea]
    readonly property var answerItems: approvalText.visible ? [cancel, confirm].concat(alwaysRow.visible ? [alwaysRow] : [],
        detailsToggle.visible ? [detailsToggle] : []) : []
    readonly property bool wordsSettled: words.settled
    readonly property Item wordsItem: words

    width: (hold !== null ? approvalText.width : contentWidth) + 2 * look.plate.card.paddingX
    height: 2 * padding + statusHeight + between + bodyHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: [face.status, face.mark === "" ? "" : skydiveMark.Accessible.name,
        face.body.kind === "question" ? approvalText.text : face.body.text].filter(part => part !== "").join(". ")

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
        text: box.face.body.kind === "answer" ? box.answerText : ""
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
        maxRows: box.look.words.lines
    }
    Fit {
        id: silenceFit
        text: box.face.body.kind === "input" ? silenceLine.drawn : ""
        font: silenceLine.labelItem.font
        wide: box.maxWidth
        narrow: box.contentWidth
    }
    Fit {
        id: faultFit
        text: box.face.body.kind === "action" ? faultAction.drawn : ""
        font: faultAction.labelItem.font
        wide: box.maxWidth
        narrow: box.contentWidth
    }

    // The plate, whole at once; its width moves over the look's
    // `lines.fade` when the box's text changes (widthMoves), never with a
    // word.
    GlassSurface {
        id: plate
        objectName: "textCard"
        height: parent.height
        width: parent.width
        Behavior on width {
            enabled: box.widthMoves && box.hold === null
            NumberAnimation { duration: box.look.lines.fade }
        }
        x: (parent.width - width) / 2
        surface: "jarvis"
        paced: true
        // The edge light moves only on a box that brings something: a
        // message, a question or a problem. The state's name and a task's
        // line keep the still thin rim.
        edgeShown: box.face.body.kind !== "none"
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
        text: box.holdWarning + "s"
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
            // title's first line, in the side ink, dimmer than the title
            // and the message beside it.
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
                color: box.look.ink.side
                text: box.holdLeft + "s"
                textFormat: Text.PlainText
                Accessible.name: box.holdLeft + " seconds left to answer"
            }

            // The status line, centred, in the message ink at the value
            // role's size, in sentence case: the label role draws capitals
            // (Tokens.js TEXT.label). A shared screen's line never wraps: its
            // task's name gives way, cut short at its end, before the
            // screen's receiver that follows it.
            Row {
                id: statusRow
                objectName: "statusRow"
                readonly property bool screen: box.face.kind === "screen"
                visible: box.open && box.face.status !== ""
                x: Math.round(box.width / 2 - width / 2)
                y: box.statusTop
                spacing: box.look.mark.gap
                // The mark's room before the name; the mark itself stands
                // over it (skydiveMark).
                Item {
                    id: markSlot
                    visible: box.markShown
                    anchors.verticalCenter: parent.verticalCenter
                    width: box.markWidth
                    height: width
                }
                Label {
                    id: statusLine
                    objectName: "statusLine"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, (statusRow.screen ? box.lineMaxWidth : box.maxWidth)
                        - (box.markShown ? box.markWidth + statusRow.spacing : 0))
                    role: "value"
                    color: box.look.ink.text
                    text: box.face.status
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: statusRow.screen ? Text.NoWrap : Text.Wrap
                    elide: statusRow.screen ? Text.ElideRight : Text.ElideNone
                }
            }

            // The user's words until the answer's first word takes their
            // place.
            Label {
                id: heardLine
                objectName: "heardLine"
                x: box.width / 2 - width / 2
                y: (box.atTop ? box.bodyTop : box.bodyTop + box.bodyHeight - height) + box.inkShift
                // The card may keep an earlier, wider caption's room.
                // Break the current words once at the card's full measure.
                width: Math.min(box.contentWidth, heardFit.atWide)
                role: "body"
                color: box.look.ink.text
                // His words whole; the label draws their last lines (heardTail).
                readonly property string whole: box.face.body.kind === "heard" ? box.face.body.text : ""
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
                visible: box.open && box.hold === null && box.face.body.kind === "heard" && text !== ""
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
                newestInk: box.look.ink.text
                olderInk: box.look.ink.text
                newestOpacity: box.look.words.newest
                middleOpacity: box.look.words.middle
                oldestOpacity: box.look.words.oldest
                x: box.width / 2 - width / 2
                y: (box.atTop ? box.bodyTop + box.wordsExtent(words) - height : box.bodyTop + box.bodyHeight - height) + box.inkShift
                width: box.contentWidth
                height: implicitHeight
                text: displayAnswer === null ? box.answerText : displayAnswer.text
                displayAnswer: box.displayAnswer
                opacity: box.open && box.face.body.kind === "answer" ? 1 : 0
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
                visible: box.open && box.face.body.kind === "input"
                role: "body"
                color: box.look.ink.text
                linkColor: box.look.ink.link
                text: box.face.body.kind === "input" ? box.face.body.text : ""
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
                visible: box.open && box.face.body.kind === "action"
                role: "body"
                color: box.look.ink.text
                linkColor: box.look.ink.link
                text: box.face.body.kind === "action" ? box.face.body.text : ""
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
                // since the whole path stands under it; a note's title wraps.
                readonly property bool nameShort: pathShown && prompt !== null && prompt.nameShort
                readonly property bool payloadShown: payload.text !== ""
                readonly property bool alwaysShown: box.hold !== null && !box.ownerQuestion && box.hold.grantable === true
                // The question runs past its first line, as a screen task's or a
                // command's does.
                readonly property bool hasMore: prompt !== null && prompt.question.indexOf("\n") !== -1
                // Why Confirm takes no answer now, which the user must see without
                // a pointer on it: a refused spoken Yes on a physical request, or
                // the reason Confirm is locked.
                readonly property string note: box.hold === null ? "" : box.hold.pressNeeded === true ? "Answer with the button or the shortcut, not by voice."
                    : box.unavailableReason
                // What Always allow saves where the card does not say it, as any
                // command in a folder, any text written to a file or a release's
                // recipients: the key's line (D139). A delete's and a move's line
                // repeat their title and path line (Policy.js `standing`). Only a
                // release's question, in VGS's own words (ChainedEngine.js
                // releaseQuestion), stands in for the line it repeats: a model
                // writes the words of an action.
                readonly property bool pathSays: prompt !== null && prompt.filePrompt && box.hold !== null
                    && (box.hold.tool === "files.delete" || box.hold.tool === "files.move")
                readonly property string scope: box.hold === null || prompt === null || pathSays
                    || typeof box.hold.label !== "string" || box.hold.label === ""
                    || box.hold.purpose === "release" && prompt.question.indexOf(box.hold.label) !== -1 ? "" : box.hold.label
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
                // Qt Text.truncated alone misses a word extending past its
                // width (https://doc.qt.io/qt-6/qml-qtquick-text.html#contentWidth-prop).
                function fits(line) {
                    return line.visible && !line.truncated && line.contentWidth <= line.width && line.contentHeight <= line.height;
                }
                readonly property bool complete: !box.ownerQuestion || fits(question) && (!hasMore || fits(questionMore))
                    && cancel.visible && confirm.visible && cancel.width >= cancel.implicitWidth && confirm.width >= confirm.implicitWidth
                readonly property string text: height < measuredHeight || !complete ? "" : question.text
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
                    color: box.look.ink.title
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
                    color: box.look.ink.text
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
                    // At the muted line's size, in the link ink and over the
                    // underline a fault's page link draws at rest, so it
                    // reads as something that opens, not a line of text.
                    role: "hint"
                    color: box.look.ink.side
                    linkColor: box.look.ink.link
                    underlineAtRest: true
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
                    color: box.look.ink.text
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
                    color: box.look.ink.side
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
                    color: box.look.ink.side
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
                    color: box.look.ink.text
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
                        color: box.look.ink.text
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
                            color: box.look.ink.side
                            text: "Always allow"
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                        }
                    }
                    PointerCursor {}
                    // keyboard-path: the Always allow this to Jarvis shortcut answers Yes with the box checked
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
                        variant: "ghost"
                        quiet: true
                        width: (answerButtons.width - answerButtons.spacing) / 2
                        text: box.ownerQuestion || box.hold !== null && box.hold.purpose === "release" ? "No" : "Cancel"
                        onClicked: takePress() && box.cancelled()
                    }
                    Answer {
                        id: confirm
                        look: box.look
                        variant: box.hold !== null && box.hold.destructive ? "danger" : "secondary"
                        iconName: variant === "danger" ? "circle-alert" : ""
                        width: (answerButtons.width - answerButtons.spacing) / 2
                        text: box.hold === null ? "" : box.ownerQuestion || box.hold.purpose === "release" ? "Yes" : box.hold.verb
                        disabledReason: box.unavailableReason
                        onClicked: takePress() && box.confirmed()
                    }
                }
            }
        }
    }

    // Skydive's mark: the shared screen's icon alone, for the user to see
    // at once that the screen is shared, and for a screen reader its one
    // sentence. On the border it stands with its middle on the border
    // line far from the orb, past the corner, on a disc of the plate's
    // solid ground, outside the clipped content so its outer half draws
    // (paintOutset); before the name it stands over the row's room for it
    // (markSlot), whose place the Row sets.
    Item {
        id: skydiveMark
        objectName: "skydiveMark"
        visible: box.open && box.face.mark !== ""
        width: box.markOnBorder ? box.look.mark.icon + 2 * box.look.mark.gap : box.look.mark.icon
        height: width
        x: box.markOnBorder ? plate.x + Math.max(plate.corner, box.look.plate.card.paddingX) : statusRow.x + markSlot.x
        y: box.markOnBorder ? (box.atTop ? box.height : 0) - height / 2 : statusRow.y + markSlot.y
        Accessible.role: Accessible.StaticText
        Accessible.name: "Your screen is shared with " + box.face.mark
        Rectangle {
            visible: box.markOnBorder
            anchors.fill: parent
            // A mark stays round under either card shape: the look's
            // `plate.full`, larger than any side, as the capsule's plate
            // rounds without glass.
            radius: box.look.plate.full
            color: plate.hintGround
        }
        Icon {
            anchors.centerIn: parent
            name: "screen-share"
            size: box.look.mark.icon
            color: box.look.ink.text
        }
    }
}
