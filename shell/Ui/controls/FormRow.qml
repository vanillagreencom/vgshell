import QtQuick
import qs.Commons
import qs.Ui

// A key/value row: its label at the left edge and its control at the right.
// A control that takes the row's allocation, a boxed input or a slider, is
// `field.maxWidth` wide. Shortcut fields use `field.shortcutWidth` and
// share the same right edge. A switch, button or short reading takes
// less room, ends on the same right edge and leaves the rest of the row to
// the label. A Label that is the control is a reading and ends its text
// there too. While the row is too narrow for the least label,
// `field.labelWidth`, beside the least control, `field.minWidth`, the
// control goes under the label (`stacked`) from the left edge. A tag
// follows the label on its line. The row reserves its full width before
// wrapping the label or moving the control below.
//
// The label and the message under it stand centred on the row as one
// block, as the control does. A control that wraps into lines, such as
// RowActions, declares `firstLineHeight`, the height of its first line
// while it wraps, read through a Loader that holds it as a Settings field
// holds its editor; the label then centres on that line and the message
// follows it. A label too long for its room wraps onto as many lines as it
// needs and never elides; the row grows to hold them. Help, including
// `labelTooltip`, belongs to the label and opens in ModalDialog. Its click
// and focus target stay separate from the value control. A dotted
// underline marks it on the row of a setting; `marksHelp` false leaves the
// mark out, on a row that reads a fact. `warning` is the row's one message
// line, a hint, a warning or an error, in the hint role and the colour
// `warningTone` names, `warning`, `danger` or `muted`. It stands under the label and wraps to the label's
// room; under the control, `field.gap` below its drawn ink, while the row
// is stacked or draws no label. `warningLink`, when set, names the words
// of `warning` that are its links, one string or a list (LinkText), and a
// link's activation emits `warningLinkActivated` with its words;
// `messageItem` is the message, for an owner that hands the keys on from
// it. A page
// reference in `warning` (LinkText) is its link, activated through
// `warningPageActivated`, and one in the `info` dialog's text through
// `infoPageActivated`, each with the page and tab. Light feedback in a
// form is this line, plain sentence-case text in a muted or status colour.
// A chip or a fill is for a state the user must act on now, with the
// action beside it. `action` is one
// control for the message, such as a RowAction that undoes what the message
// names: it draws on the message's line at the end of the message's room,
// only while the row has a message, and the message wraps `stack.inline`
// before it. It centres on the message and keeps the message's height: an
// action taller than the message overhangs it and does not count in
// `inkBelow`, so showing or hiding it moves no row and no heading below.
// Where that would leave the message less than `field.labelWidth`, as in a
// narrow flyout, the action goes on a line of its own, `field.gap` under
// the message, from the message's start. While the row has a message
// it takes room under it, so the next item of its column that is no
// key/value row starts `stack.group` below it
// (Theme.subTextRoom); a key/value row stands by ink.
// A hidden action takes no room. While
// `labelColumn` is false the row draws no label and keeps
// no row height: the control takes the standalone allocation at its own height, as a
// Field whose label stands above its control does. `valueX` is where the
// control starts, for content that belongs under it. Width comes from
// the parent. `inkBelow` is how far above its bottom edge the row's
// lowest drawn part ends, its label, its control as drawn, its message or
// an action on a line of its own under that message, since each
// centres in a taller row box. `inkAbove` is how far below its top edge
// the highest drawn part starts.
// `lineAbove()` and `lineBelow()` read the same, but a text line, the
// label, a Label in the slot or the message, by its font rather than the
// glyphs it holds (`fontAbove()`, `fontBelow()`), so key/value rows of one
// role keep one pitch whatever they read.
// A row with a label beside its control is a key/value row
// (`keyValueRow`), and one under another key/value row of its column
// (`rowAbove`), or a row with no label that sets `standsWithoutLabel`,
// stands `stack.page` under that row's drawn ink, from its lowest drawn
// part (`lineBelow()`) to this row's highest (`lineAbove()`),
// whatever either control draws in its row box: `inkTop` is that space
// less the room the columns already put there, negative where that room
// exceeds it. The row is the one place that measures it, for a bare row
// and for a Field, so both stand by one rule: every key/value row is a
// FormRow, while a Field has no message, tone or action to build a bare
// row's on. `placed` is the item its
// column places: the row itself, which then takes `inkTop` above its row
// box (`shift`) and draws its label, control and message that far down,
// or a Field that holds it, which takes `inkTop` as its top padding. The
// row box stays `row.height` either way, and a row under anything that is
// no key/value row, such as a section's heading, keeps that item's
// spacing. In a GroupList that pads its rows the list places them, so a row
// reads none above it there.
Item {
    id: root

    property string label: ""
    property string tag: ""
    property string tagTone: "neutral"
    property real controlMinimumWidth: Theme.field.minWidth
    property var setupBlock: null
    property Item setupEditor: null
    property Item setupMark: null
    property bool setupOwnerReady: false
    property bool referenced: false
    property string stateLine: ""
    // A field that owns a save refusal can use the same message slot.
    // ValueSourceRow also keeps the source's words and actions there.
    property var refusal: null
    readonly property string refusalMessage: refusal === null ? "" : refusal.message + (refusal.action === "" ? "" : " " + refusal.action)
    property string warning: refusalMessage
    property var warningLink: refusal === null ? "" : refusal.action
    property string warningTone: refusal === null ? "warning" : "danger"
    property string info: ""
    property string labelTooltip: ""
    property bool marksHelp: true
    property bool labelColumn: true
    property Item placed: root
    // Whether a row with no label stands under the row above it as a
    // key/value row does: a line of its own on the value column in a row's
    // place, such as a stored key list's one sentence under its Settings
    // field (StatusLine), which centred in its row box would stand by a
    // label it does not draw. Any other row with no label, as a list's Add
    // under its items, keeps its column's spacing.
    property bool standsWithoutLabel: false
    default property alias control: slot.data
    readonly property bool keyValueRow: labelColumn
    // The key/value row the placed item stands under, and the room the
    // columns already put between the two: the spacing of the column that
    // holds both and the top padding of each column the placed item is the
    // first shown item of. The first group of a GroupList stands at the
    // list's top, so the search goes on above the list; a later group keeps
    // the list's gap and hairline. null for a row with no label beside its
    // control, save one that `standsWithoutLabel`, under anything that is
    // no key/value row, or under nothing. A Column lays out only its shown,
    // sized children
    // (https://doc.qt.io/qt-6/qml-qtquick-column.html). A Repeater that
    // moves its rows reorders its parent's children with no change of
    // `children`, so the search reads the place in its column of each item
    // it climbs from and of the item it stops at (`Positioner.index`),
    // which the Column sets as it lays the moved rows out. Of another bare
    // row it reads only values that row's own bindings compute (`rowShown`,
    // `belowLine`): Qt 6.11.2 keeps a binding's trigger on an item's height
    // or place it read before, so a row that read another row's geometry
    // and then moved above it would run again inside that row's change
    // and log a binding loop. A Field takes its space as top padding, which
    // moves none of the parts its lineBelow() reads, so it is read as is.
    // A Loader that holds the placed item, as a row built only where it is
    // used is held, stands in its place: its column places the Loader, which
    // takes the item's size (https://doc.qt.io/qt-6/qml-qtquick-loader.html).
    readonly property var rowAbove: {
        if (!labelColumn || (label === "" && !standsWithoutLabel)) return null;
        let room = 0;
        for (let at = placed; at.parent !== null; ) {
            void at.Positioner.index;
            const holder = at.parent;
            if (holder instanceof Loader) {
                at = holder;
                continue;
            }
            const list = holder.parent instanceof GroupList ? holder.parent : null;
            if (!(holder instanceof Column) && list === null) return null;
            const siblings = holder.children;
            let below = true;
            for (let i = siblings.length - 1; i >= 0; i--) {
                const item = siblings[i];
                if (item === at) below = false;
                else if (!below && (item.rowShown ?? (item.visible && item.width > 0 && item.height > 0))) {
                    void item.Positioner.index;
                    return list === null && item.keyValueRow === true ? { item: item, room: room + holder.spacing } : null;
                }
            }
            if (list !== null && list.dividedRows) return null;
            if (list === null) room += holder.topPadding;
            at = list === null ? holder : list;
        }
        return null;
    }
    // The row above must still read as shown when this reads it. QML
    // marks an item and its QObject children deleted as it starts to destroy
    // them, before the item leaves its parent
    // (QQmlPrivate::qdeclarativeelement_destructor, Qt 6.11 qqmlengine.cpp).
    // The mark emits no change, so rowAbove still names the item, and a
    // marked item reads every property as undefined, `visible` and
    // `children` included (QObjectWrapper::getQmlProperty), while
    // `instanceof` still holds: run under scripts/qml-unit.sh on Qt 6.11.2
    // by tst_field_row_above_teardown.qml. Ink is drawn in whole pixel rows
    // on whole-pixel item edges, as Section measures it, so this counts
    // whole rows. It reads the row box's own top, not `lineAbove()`, which
    // counts `shift`.
    readonly property real inkTop: rowAbove === null || !rowAbove.item.visible ? 0 : Theme.stack.page - rowAbove.room - Math.floor(lineBelowOf(rowAbove.item)) - Math.floor(drawnAbove(true))
    // Whether the row's column lays it out, and lineBelow(), as values a
    // row under it reads.
    readonly property bool rowShown: visible && width > 0 && height > 0
    readonly property real belowLine: lineBelow()
    // The part of `inkTop` the row takes above its row box: all of it for a
    // row its column places, none for one a Field places.
    readonly property real shift: placed === root ? inkTop : 0
    property alias action: actionSlot.data
    readonly property Item actionItem: actionSlot.visibleChildren.length > 0 ? actionSlot.visibleChildren[0] : null
    readonly property bool actionBelow: actionItem !== null && textWidth - actionItem.width - Theme.stack.inline < Theme.field.labelWidth
    readonly property real actionRoom: actionItem === null || actionBelow ? 0 : actionItem.width + Theme.stack.inline
    readonly property real messageLine: actionBelow ? message.height + Theme.field.gap + actionItem.height : message.height
    readonly property real labelRoom: Theme.field.labelWidth + Theme.field.labelGap
    readonly property real tagRoom: tagLoader.active ? tagLoader.width + Theme.stack.inline : 0
    readonly property real markRoom: setupMark !== null && setupMark.width > 0 ? setupMark.width + Theme.stack.inline : 0
    readonly property real fixedColumnWidth: {
        for (const child of slot.children) {
            if (child.rowColumnWidth !== undefined) return child.rowColumnWidth;
        }
        return 0;
    }
    readonly property real minimumControl: fixedColumnWidth > controlMinimumWidth ? fixedColumnWidth : controlMinimumWidth
    readonly property real minimumLabel: tagRoom > 0 ? Math.min(Theme.field.labelWidth, labelText.implicitWidth) + tagRoom + markRoom : Theme.field.labelWidth
    readonly property bool stacked: labelColumn && width < minimumLabel + Theme.field.labelGap + minimumControl
    readonly property bool beside: labelColumn && !stacked
    // The control's allocation, read from the row's width alone, so a
    // control that fills it moves nothing that sets it.
    readonly property real valueRoom: Math.max(0, beside ? width - labelRoom : width)
    // A slider says of itself that it fills the row under its label
    // (`fillsStackedRow`); a choice or a text keeps the column's limit there.
    readonly property bool fillsRow: stacked && Array.from(slot.children).some(child => child.fillsStackedRow === true)
    readonly property real columnLimit: labelColumn ? (fixedColumnWidth || Theme.field.maxWidth) : Theme.control.maxWidth
    readonly property real valueLimit: fillsRow ? Theme.control.maxWidth : columnLimit
    readonly property real valueWidth: Math.min(valueRoom, valueLimit)
    // How far the control reaches in the slot, up to the room it has.
    readonly property real valueExtent: {
        let end = 0;
        for (const child of slot.children) {
            if (child.visible) end = Math.max(end, child.x + child.width);
        }
        return Math.min(end, valueRoom);
    }
    readonly property real valueX: beside ? width - valueExtent : 0
    // The room of the label, and of the message under it.
    readonly property real textWidth: beside ? Math.max(0, valueX - (valueExtent > 0 ? Theme.field.labelGap : 0)) : width
    // Where the control's drawn ink ends in the slot, read as lineBelow()
    // reads the slot: a Label by its font, any other control as drawn. An
    // empty slot ends at its box. Ink is drawn in whole pixel rows, so a
    // part of a row counts as the whole row.
    readonly property real controlInk: {
        let bottom = -Infinity;
        for (const child of slot.children) {
            if (child.visible) bottom = Math.max(bottom, child.y + child.height - (child instanceof Label ? fontBelow(child) : Theme.inkBelow(child)));
        }
        return bottom === -Infinity ? slot.height : Math.ceil(bottom);
    }
    readonly property string dialogText: labelTooltip === "" ? info : info === "" ? labelTooltip : labelTooltip + "\n" + info
    // A row a Field places leaves this room to the Field.
    readonly property real subTextRoom: placed === root ? Theme.subTextRoom(stateLine !== "" || warning !== "", Positioner.index, Positioner.isLastItem, parent) : 0
    readonly property real labelHeight: labelColumn && label !== "" ? labelText.implicitHeight : 0
    readonly property real stateHeight: stateLine === "" ? 0 : stateNote.height
    readonly property real stateGap: stateLine !== "" && warning !== "" ? Theme.row.lineGap : 0
    readonly property real messageHeight: stateHeight + stateGap + (warning === "" ? 0 : messageLine)
    // The label and its message as one block beside the control, and the
    // blank its fonts leave at the two ends, so the block centres on what
    // it draws.
    readonly property real textHeight: labelHeight + messageHeight
    readonly property real textAbove: labelHeight > 0 ? fontAbove(labelText.labelItem) : fontAbove(messageProbe)
    readonly property real textBelow: warning !== "" ? (actionBelow ? 0 : fontBelow(messageProbe)) : stateNote.item === null ? 0 : fontBelow(stateNote.item)
    // Where the control and the label start while the row box follows them:
    // under each other, and beside a control that wraps into lines, whose
    // first line stands on the row's.
    readonly property real slotLead: !beside ? (labelHeight > 0 ? labelHeight + (valueExtent > 0 ? Theme.field.gap : 0) : 0)
        : controlFirstLine > 0 ? Math.max(0, Math.round((Theme.row.height - controlFirstLine) / 2)) : 0
    readonly property real labelLead: beside && controlFirstLine > 0 ? slotLead + labelText.topForCapCenter(controlFirstLine) : 0
    // The row box and where its parts start in it, each from the row box's
    // top, so the space above it reads none of them. The box is whole
    // pixels, as every edge that ink is measured from.
    readonly property real boxHeight: Math.ceil(!beside ? slotLead + slot.height
        : controlFirstLine > 0 ? Math.max(Theme.row.height, slotLead + slot.height, labelLead + textHeight)
        : Math.max(Theme.row.height, slot.height, textHeight + (messageHeight > 0 ? Theme.field.gap : 0)))
    readonly property bool centred: beside && controlFirstLine === 0
    // Text in a reading shares the label's baseline. A row of several
    // controls can expose its first text baseline through baselineOffset.
    readonly property real controlBaseline: {
        const children = slot.visibleChildren;
        if (children.length !== 1) return 0;
        const control = children[0];
        if (control instanceof Label && control.lineCount === 1
            || control instanceof Row && control.baselineOffset > 0)
            return control.y + control.baselineOffset;
        return 0;
    }
    readonly property bool sharesBaseline: centred && labelHeight > 0 && labelText.lineCount === 1
        && messageHeight === 0 && controlBaseline > 0
    readonly property real labelBaseline: labelText.labelItem.baselineOffset
    readonly property real labelTop: !centred ? labelLead
        : sharesBaseline ? Math.max(labelText.topForCapCenter(boxHeight), controlBaseline - labelBaseline)
        : messageHeight === 0 && labelText.lineCount <= 1 ? labelText.topForCapCenter(boxHeight)
        : Math.round((boxHeight - (textHeight - textAbove - textBelow)) / 2 - textAbove)
    readonly property real slotTop: sharesBaseline ? labelTop + labelBaseline - controlBaseline
        : centred ? Math.round((boxHeight - slot.height) / 2) : slotLead
    readonly property real stateTop: beside || (labelHeight > 0 && valueExtent === 0) ? labelTop + labelHeight : slotTop + controlInk + Theme.field.gap
    readonly property real messageTop: stateTop + stateHeight + stateGap
    readonly property real ownHeight: Math.max(boxHeight, slotTop + slot.height, warning === "" && stateLine === "" ? 0 : stateTop + messageHeight) + subTextRoom
    // The first line of a control that wraps into lines, 0 beside a control of one box.
    readonly property real controlFirstLine: {
        for (const child of slot.children) {
            const control = child instanceof Loader ? child.item : child;
            if (child.visible && control !== null && control.firstLineHeight > 0) return control.firstLineHeight;
        }
        return 0;
    }
    readonly property Item messageItem: message
    signal warningLinkActivated(string words)
    signal refusalActivated()
    signal warningPageActivated(string page, string tab)
    signal infoPageActivated(string page, string tab)
    signal setupActivated(string page, string tab, int reason)

    // Whether ITEM is the row's control or inside it, not its label, its
    // message or its action.
    function holdsControl(item) {
        for (let at = item; at !== null && at !== root; at = at.parent) {
            if (at === slot) return true;
        }
        return false;
    }

    readonly property real inkBelow: drawnBelow(false)
    readonly property real inkAbove: shift + drawnAbove(false)
    // A titled Pane removes only the label's centring room from its first
    // row. The label then starts where an unboxed SectionHeader starts.
    readonly property real titleLabelInset: labelColumn && label !== "" ? shift + labelTop : 0
    // The middle of the capitals of the label's first line.
    readonly property real labelCentre: titleLabelInset - labelText.topForCapCenter(0)
    function lineBelow() { return drawnBelow(true); }
    function lineAbove() { return shift + drawnAbove(true); }

    // How far above ITEM's bottom edge the row it ends with stops, read by
    // lineBelow() as Theme.inkBelow reads ink: a row or a field by its own,
    // a Column by its last shown child above its bottom padding, a
    // GroupList by its last shown group, a Loader by its item, and anything
    // else as drawn.
    function lineBelowOf(item) {
        if (typeof item.belowLine === "number") return item.belowLine;
        if (typeof item.lineBelow === "function") return item.lineBelow();
        if (item instanceof Loader) return item.item instanceof Item ? item.height - item.item.height + lineBelowOf(item.item) : 0;
        const list = item instanceof GroupList;
        if (!list && !(item instanceof Column)) return Theme.inkBelow(item);
        const shown = (list ? Array.from(item.groups) : Array.from(item.children)).filter(child => child instanceof Item && child.visible && child.width > 0 && child.height > 0);
        if (shown.length === 0) return Theme.inkBelow(item);
        const last = shown[shown.length - 1];
        return (list ? item.height - last.y - last.height : item.bottomPadding) + lineBelowOf(last);
    }

    // A text line's top and bottom by its font, not the glyphs it holds:
    // the capital top, and the last baseline plus the font's descent, or
    // the baseline for a role drawn in capitals. TEXT is a Label, or a probe
    // Label of a LinkText's role, whose lines share one line box, so its
    // last baseline stands as far above its bottom. The descent is the
    // font's height less its ascent, the capital centre plus half the
    // capital height: QFontMetricsF::height() is always ascent() + descent()
    // (https://doc.qt.io/qt-6/qfontmetricsf.html#height).
    function fontAbove(text) { return text.capTop(); }
    function fontBelow(text) {
        const baseline = text.height - text.lastBaseline();
        if (text.typography.uppercase) return baseline;
        const capital = text.baselineOffset - text.capTop();
        return baseline - (text.fontHeight - text.capCentre - capital / 2);
    }
    // A link's underline, under the descent line, still ends the message.
    function messageBelow() {
        const line = fontBelow(messageProbe);
        return message.linked ? Math.min(line, message.inkBelow) : line;
    }

    // How far above its bottom edge the row's lowest drawn part ends, each
    // text line read by its font while BYFONT holds and by its glyphs
    // otherwise.
    function drawnBelow(byFont) {
        let bottom = labelColumn && label !== "" ? labelText.y + labelText.height - (byFont ? fontBelow(labelText.labelItem) : labelText.inkBelow) : 0;
        for (const child of slot.children) {
            if (child.visible) bottom = Math.max(bottom, slot.y + child.y + child.height - (byFont && child instanceof Label ? fontBelow(child) : Theme.inkBelow(child)));
        }
        if (tagLoader.visible) bottom = Math.max(bottom, tagLoader.y + tagLoader.height);
        if (stateNote.visible && stateNote.item !== null)
            bottom = Math.max(bottom, stateNote.y + stateNote.height - (byFont ? fontBelow(stateNote.item) : Theme.inkBelow(stateNote)));
        if (message.visible) bottom = Math.max(bottom, message.y + message.height - (byFont ? messageBelow() : message.inkBelow));
        if (actionSlot.visible && root.actionBelow) bottom = Math.max(bottom, actionSlot.y + actionSlot.height);
        return height - bottom;
    }

    // How far below the row box's top the row's highest drawn part starts,
    // read as drawnBelow reads.
    function drawnAbove(byFont) {
        let top = labelColumn && label !== "" ? labelTop + (byFont ? fontAbove(labelText.labelItem) : labelText.inkAbove) : ownHeight;
        if (tagLoader.visible) top = Math.min(top, tagLoader.y - shift);
        if (stateNote.visible && stateNote.item !== null)
            top = Math.min(top, stateTop + (byFont ? fontAbove(stateNote.item) : Theme.inkAbove(stateNote)));
        if (message.visible) top = Math.min(top, messageTop + (byFont ? fontAbove(messageProbe) : message.inkAbove));
        for (const child of slot.children) {
            if (child.visible) top = Math.min(top, slotTop + child.y + (byFont && child instanceof Label ? fontAbove(child) : Theme.inkAbove(child)));
        }
        return Math.min(top, ownHeight);
    }

    function toneColor(name) {
        if (name === "warning") return Theme.color.warning;
        if (name === "danger") return Theme.color.danger;
        if (name === "muted") return Theme.text.hint.color;
        console.error("FormRow: no warningTone named " + JSON.stringify(name));
        return Theme.color.warning;
    }

    // Smoke rows read this hook to verify all key/value rows use one
    // height without depending on the private tree shape.
    objectName: "fieldRow"
    implicitWidth: (labelColumn ? labelRoom : 0) + Math.max(Theme.field.minWidth, Math.min(columnLimit, slot.childrenRect.width))
    implicitHeight: shift + ownHeight

    InfoButton {
        id: labelText
        objectName: "fieldLabel"
        role: "label"
        title: root.label
        referenced: root.referenced && visible
        info: root.dialogText
        helpMark: root.marksHelp
        visible: root.labelColumn
        // A short label's focus and pointer bounds end before its tag.
        readonly property real room: Math.max(0, root.textWidth - root.markRoom - root.tagRoom)
        width: root.tagRoom > 0 ? Math.min(implicitWidth, room) : room
        // Wrap prefers word boundaries and keeps an overlong word inside
        // the column: https://doc.qt.io/qt-6/qml-qtquick-text.html#wrapMode-prop
        wrapMode: Text.Wrap
        y: root.shift + root.labelTop
        onInfoPageActivated: (page, tab) => root.infoPageActivated(page, tab)
    }

    Loader {
        id: tagLoader
        active: root.labelColumn && root.tag !== ""
        visible: active
        // A Loader can outlive its sibling during row teardown.
        readonly property bool placed: active && labelText?.visible !== undefined
        width: placed ? Math.min(item?.implicitWidth ?? 0, Math.max(0, root.width - root.markRoom - Theme.stack.inline - Math.min(labelText.implicitWidth, Theme.field.labelWidth))) : 0
        x: placed ? labelText.width + Theme.stack.inline : 0
        y: placed ? labelText.y - labelText.topForCapCenter(height) : 0
        sourceComponent: Badge {
            text: root.tag
            tone: root.tagTone
            tooltip: width < implicitWidth ? text : ""
        }
    }

    // The row owns the mark once it exists: completion can hide its icon
    // while the modal or its deferred focus return still needs the owner.
    // A row that never needs it has no Loader or dormant modal tree.
    function mountSetupMark() {
        if (!setupOwnerReady || setupMark !== null || !labelColumn || setupBlock === null) return;
        const component = Qt.createComponent("SetupWarning.qml");
        // Keep the icon in the label's subtree, before the editor in Tab order.
        const mark = component.createObject(labelText, {
            label: Qt.binding(() => root.label),
            setupBlock: Qt.binding(() => root.labelColumn ? root.setupBlock : null),
            editor: Qt.binding(() => root.setupEditor),
            screenOwner: root,
            x: Qt.binding(() => Math.min(labelText.implicitWidth, labelText.width) + root.tagRoom + Theme.stack.inline)
        });
        if (mark === null) throw new Error(component.errorString());
        mark.y = Qt.binding(() => -labelText.topForCapCenter(mark.height));
        mark.setupActivated.connect(root.setupActivated);
        setupMark = mark;
    }
    // Create in the row's live QML context. Navigation can retire the
    // context before a deferred callback's QObject is destroyed.
    onSetupBlockChanged: mountSetupMark()
    onLabelColumnChanged: mountSetupMark()
    Component.onCompleted: {
        setupOwnerReady = true;
        mountSetupMark();
    }
    Component.onDestruction: setupOwnerReady = false

    Item {
        id: slot
        // InputWidth reads the allocation through layout wrappers. A bounded
        // composite owns its inner inputs, so they keep its rail/readout split.
        readonly property real inputWidth: width
        x: root.valueX
        width: root.valueWidth
        height: {
            let bottom = 0;
            for (const child of children) {
                if (child.visible) bottom = Math.max(bottom, child.y + child.height);
            }
            return bottom;
        }
        y: root.shift + root.slotTop
        // The row owns a reading's alignment: it ends on the controls' edge
        // beside the label, and starts under it while the row is stacked.
        onChildrenChanged: {
            for (const child of children) {
                if (child instanceof Label) child.horizontalAlignment = Qt.binding(() => root.beside ? Text.AlignRight : Text.AlignLeft);
            }
        }
    }

    Loader {
        id: stateNote
        active: root.stateLine !== ""
        visible: active
        y: root.shift + root.stateTop
        width: root.textWidth
        sourceComponent: Label {
            role: "hint"
            color: Theme.color.text
            text: root.stateLine
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
        }
    }

    LinkText {
        id: message
        role: "hint"
        text: root.warning
        link: root.warningLink
        color: root.toneColor(root.warningTone)
        visible: root.warning !== ""
        y: root.shift + root.messageTop
        width: Math.max(0, root.textWidth - root.actionRoom)
        wrapMode: Text.Wrap
        onActivated: words => {
            if (root.refusal !== null && words === root.refusal.action) root.refusalActivated();
            else root.warningLinkActivated(words);
        }
        onPageActivated: (page, tab) => root.warningPageActivated(page, tab)
    }

    Item {
        id: actionSlot
        visible: message.visible
        x: root.actionBelow ? 0 : root.textWidth - width
        y: root.shift + root.messageTop + (root.actionBelow ? root.messageLine - height : Math.round((root.messageLine - height) / 2))
        width: root.actionItem === null ? 0 : root.actionItem.width
        height: root.actionItem === null ? 0 : root.actionItem.height
    }

    // One line of the message's role, for its font's lines (fontBelow).
    Label {
        id: messageProbe
        visible: false
        role: "hint"
    }
}
