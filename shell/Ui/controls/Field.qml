import QtQuick
import qs.Commons
import qs.Ui

// A labelled control with one line of help: the control goes in the body,
// `label` above it, or beside it in the shared FormRow when `inline`
// holds. The row draws the one line, its message: `hint`, and `error` in
// its place in the error colour while that is set, under the label of an
// inline field and under the control of any other. `hintLink`, when set,
// names words of the hint drawn as a link, which the pointer, Return,
// Enter and Space activate through `hintLinkActivated`; the error line
// carries none. A page reference in the hint (LinkText) is its link,
// activated through `hintPageActivated`, and one in the `info` dialog's
// text through `infoPageActivated`. `marksHelp` false leaves the dotted
// underline out of a label whose row is no setting (FormRow).
// `lines` are further lines under the row, each in the hint role, such as
// what a setup step still needs, and `output`, a program's own text such as
// a failed install's last lines, one block under them in the code role and
// the muted text tone, so it recedes behind the plain lines and keeps the
// mono face machine text takes. Form feedback is a plain sentence-case
// line; a chip or a fill marks only a state the user must act on now.
// `inkBelow` is how far above its bottom edge the lowest drawn part
// ends: the row's or its lines'. Width comes from the parent; the row and
// the lines sit `field.paddingX` in from each side. The default is zero,
// so a field's unboxed label sits on the container's content edge; FormRow
// caps the control's allocation. `valueX` is where the control starts, for
// content that belongs under it.
// `subText` holds while the lines, the hint or the error line show; the
// field then takes room under them so the next item of its column that is
// no key/value row starts `stack.group` below the last line
// (Theme.subTextRoom). An inline field with a label is a key/value row,
// as is one with none that sets `standsWithoutLabel` (FormRow), and one
// under another key/value row of its column (`keyValueRow`) stands
// `stack.page` under that row's drawn ink, from its lowest drawn part to
// this row's highest, whatever either control draws in its row box, by
// the rule a bare FormRow stands by: its FormRow searches for the row
// above and measures the space (FormRow `rowAbove`, `inkTop`), and the
// field takes it as its top padding. A text line, the label, a Label
// value, the lines and the hint, counts from its capital top to its
// font's descent line, or its baseline in a role drawn in capitals, not by
// the glyphs it holds, so rows of one role keep one pitch whatever they
// read (FormRow.lineAbove, `lineBelow()`); a control counts as drawn
// (Theme.inkAbove, Theme.inkBelow). The top padding takes out of that
// space the column's spacing and both blanks, and goes negative where
// those exceed it, so the row boxes overlap where the controls draw less
// than the box. A field that is the first item of a column, such as the
// editor of a SettingField, reads the row above that column. A set
// `disabledReason` goes to the control that takes one (DisabledReason); a
// reason no control takes is logged.
Column {
    id: root

    property string label: ""
    property string tag: ""
    property string tagTone: "neutral"
    property real controlMinimumWidth: Theme.field.minWidth
    property var setupBlock: null
    property Item setupEditor: null
    property Item stackedSetup: null
    property bool setupOwnerReady: false
    property bool referenced: false
    // A state sentence in normal ink before the muted hint.
    property string stateLine: ""
    property string hint: ""
    property string info: ""
    property string labelTooltip: ""
    property string error: ""
    property string hintLink: ""
    // "warning" draws the hint in the warning colour, a reading the user
    // should act on, such as a stage that fires before an earlier one.
    property string hintTone: ""
    property var lines: []
    property var output: []
    property bool inline: Theme.field.inline
    property string disabledReason: ""
    property bool standsWithoutLabel: false
    property bool marksHelp: true
    default property alias control: controlRow.control
    // The control that takes the reason, or null.
    readonly property Item reasonTarget: {
        for (const child of controlRow.control)
            if (child.disabledReason !== undefined) return child;
        return null;
    }
    // The width the label, the control's row and the hint share: the
    // column's own, less its padding, since a positioner does not narrow
    // its children.
    readonly property real bodyWidth: width - leftPadding - rightPadding
    readonly property real valueX: leftPadding + controlRow.valueX
    readonly property real valueWidth: controlRow.valueWidth
    readonly property bool lined: lines.length > 0 || output.length > 0
    readonly property bool subText: lined || stateLine !== "" || error !== "" || hint !== ""
    // A row a key/value row under it is spaced from by ink; a column that
    // holds rows of one setting, such as a SettingField, declares it too.
    readonly property bool keyValueRow: controlRow.keyValueRow
    signal hintLinkActivated()
    signal hintPageActivated(string page, string tab)
    signal infoPageActivated(string page, string tab)
    signal setupActivated(string page, string tab, int reason)

    Binding {
        target: root.reasonTarget
        property: "disabledReason"
        value: root.disabledReason
        when: root.reasonTarget !== null && root.disabledReason !== ""
    }
    function judgeReason() {
        if (disabledReason !== "" && reasonTarget === null)
            console.error("Field: disabledReason=" + JSON.stringify(disabledReason) + " no control takes it, label=" + JSON.stringify(label));
    }
    onDisabledReasonChanged: judgeReason()
    Component.onCompleted: {
        judgeReason();
        setupOwnerReady = true;
        mountStackedSetup();
    }
    Component.onDestruction: setupOwnerReady = false

    function mountStackedSetup() {
        if (!setupOwnerReady || stackedSetup !== null || inline || setupBlock === null) return;
        const component = Qt.createComponent("SetupWarning.qml");
        const mark = component.createObject(labelLine, {
            label: Qt.binding(() => root.label),
            setupBlock: Qt.binding(() => root.inline ? null : root.setupBlock),
            editor: Qt.binding(() => root.setupEditor),
            screenOwner: root,
            x: Qt.binding(() => Math.min(fieldLabel.implicitWidth, fieldLabel.width) + Theme.stack.inline)
        });
        if (mark === null) throw new Error(component.errorString());
        mark.y = Qt.binding(() => -fieldLabel.topForCapCenter(mark.height));
        mark.setupActivated.connect(root.setupActivated);
        stackedSetup = mark;
    }
    onSetupBlockChanged: mountStackedSetup()
    onInlineChanged: mountStackedSetup()

    // The space above a key/value row, which its row measures (FormRow
    // `inkTop`), so a Field and a bare FormRow stand by one rule.
    topPadding: controlRow.inkTop
    leftPadding: Theme.field.paddingX
    rightPadding: Theme.field.paddingX
    bottomPadding: Theme.subTextRoom(subText, Positioner.index, Positioner.isLastItem, parent)
    spacing: Theme.field.gap

    readonly property real titleLabelInset: inline ? topPadding + controlRow.titleLabelInset : 0
    readonly property real labelCentre: inline ? topPadding + controlRow.labelCentre : 0

    // No child's `y` is read, since a positioner sets it on a later polish
    // than a page's height is read for a resize (Theme.inkBelow).
    readonly property real inkBelow: bottomPadding + (lined ? Theme.inkBelow(subLines) : controlRow.inkBelow)

    // inkBelow with each text line read by its font: where a key/value
    // row under this one measures from.
    function lineBelow() {
        if (!lined) return bottomPadding + controlRow.lineBelow();
        const drawn = Array.from(subLines.children).filter(child => child instanceof Label && child.visible);
        return bottomPadding + (drawn.length === 0 ? 0 : controlRow.fontBelow(drawn[drawn.length - 1]));
    }

    Item {
        id: labelLine
        visible: root.label !== "" && !root.inline
        width: root.bodyWidth
        height: fieldLabel.implicitHeight

        InfoButton {
            id: fieldLabel
            role: "label"
            helpMark: root.marksHelp
            referenced: root.referenced && labelLine.visible
            title: root.label
            info: root.labelTooltip === "" ? root.info : root.info === "" ? root.labelTooltip : root.labelTooltip + "\n" + root.info
            width: Math.max(0, parent.width - (root.stackedSetup === null || root.stackedSetup.width === 0 ? 0 : root.stackedSetup.width + Theme.stack.inline))
            wrapMode: Text.Wrap
            onInfoPageActivated: (page, tab) => root.infoPageActivated(page, tab)
        }

    }

    FormRow {
        id: controlRow
        width: root.bodyWidth
        label: root.label
        tag: root.tag
        tagTone: root.tagTone
        controlMinimumWidth: root.controlMinimumWidth
        setupBlock: root.setupBlock
        setupEditor: root.setupEditor
        referenced: root.referenced
        info: root.info
        labelTooltip: root.labelTooltip
        labelColumn: root.inline
        standsWithoutLabel: root.standsWithoutLabel
        marksHelp: root.marksHelp
        placed: root
        stateLine: root.stateLine
        warning: root.error !== "" ? root.error : root.hint
        warningTone: root.error !== "" ? "danger" : root.hintTone === "warning" ? "warning" : "muted"
        warningLink: root.error !== "" ? "" : root.hintLink
        onWarningLinkActivated: root.hintLinkActivated()
        onWarningPageActivated: (page, tab) => root.hintPageActivated(page, tab)
        Component.onCompleted: infoPageActivated.connect(root.infoPageActivated)
        onSetupActivated: (page, tab, reason) => root.setupActivated(page, tab, reason)
    }

    Column {
        id: subLines
        visible: root.lined
        width: root.bodyWidth
        spacing: Theme.field.gap

        Repeater {
            model: root.lines
            Label {
                required property string modelData
                role: "hint"
                text: modelData
                width: subLines.width
                wrapMode: Text.Wrap
            }
        }

        Label {
            visible: root.output.length > 0
            role: "code"
            text: root.output.join("\n")
            color: Theme.color.textMuted
            width: subLines.width
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
        }
    }
}
