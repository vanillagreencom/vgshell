import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit

// A list of entries (EntryList) in its three forms, an entry of one field,
// one of several and a row of text, as its callers give them. Every control
// of an entry stands inside it, one hairline on its bottom edge divides it
// from the next and none its own lines. The cross at its end names the
// entry, asks first where the action says so and gives the keyboard to what
// takes the entry's place, on a page that stays where it was. Whatever the
// form, the control ends on one line down the list, on the entry's name's
// line, with even room above and below the entry's ink. Add is the
// last row, and a new entry opens with the keyboard in its first field.
Item {
    id: root
    width: 1960
    height: 700

    property var asked: []
    property var acts: []

    function lineRows(count) {
        return Array.from({ length: count }, (_, i) => ({ key: String(i + 1), text: "Studio " + (i + 1), remove: root.removal("Studio " + (i + 1), true) }));
    }
    function removal(name, confirm) {
        return { key: "remove", text: "Remove", name: "Remove " + name, confirm: confirm, question: "" };
    }

    component Lists: ScrollArea {
        id: page
        property alias one: one
        property alias several: several
        property alias plain: plain
        height: 500
        // A Settings page's rows sit in TabPages, a focus scope as tall as
        // the page.
        FocusScope {
            width: page.contentWidth
            height: lists.height
            Column {
                id: lists
                width: parent.width
                Item { width: 1; height: 200 }
                EntryList {
                    id: one
                    width: parent.width
                    addText: "Add hidden account"
                    field: Component {
                        SettingField {
                            key: "account"
                            spec: ({ type: "string", label: "Account" })
                            value: entry.text
                        }
                    }
                    onAsked: question => root.asked = root.asked.concat([question])
                    onActed: (key, action) => {
                        root.acts = root.acts.concat([[key, action.key]]);
                        one.rows = one.rows.filter(row => row.key !== key);
                    }
                    onAdded: one.rows = one.rows.concat([{ key: "new", text: "", remove: root.removal("this hidden account", false) }])
                }
                EntryList {
                    id: several
                    width: parent.width
                    addText: "Add backup model"
                    fields: Component {
                        Column {
                            id: rows
                            readonly property string name: entry.text
                            spacing: Theme.stack.row
                            Repeater {
                                model: ["Provider", "Model", "Effort"]
                                SettingField {
                                    required property string modelData
                                    key: modelData
                                    spec: ({ type: "string", label: modelData })
                                    value: rows.name
                                }
                            }
                        }
                    }
                    onAsked: question => root.asked = root.asked.concat([question])
                    onActed: (key, action) => root.acts = root.acts.concat([[key, action.key]])
                    onAdded: several.rows = several.rows.concat([{ key: "new", text: "No provider", remove: root.removal("this backup model", false) }])
                }
                EntryList {
                    id: plain
                    width: parent.width
                    onAsked: question => root.asked = root.asked.concat([question])
                    onActed: (key, action) => root.acts = root.acts.concat([[key, action.key]])
                }
                Item { width: 1; height: 400 }
            }
        }
    }
    Component { id: pageComponent; Lists {} }
    // Entries under a setting's row, as its stored keys are.
    Component {
        id: attachedComponent
        GroupList {
            property alias list: keys
            width: 700
            EntryList {
                id: keys
                attached: true
                rows: root.lineRows(3)
                // A line whose lower part is blank, which moves no divider.
                field: Component { Item { readonly property real inkBelow: 12; height: Theme.row.height + 12 } }
            }
        }
    }

    UnitCase {
        name: "entrylist"
        when: windowShown

        function init() {
            root.asked = [];
            root.acts = [];
        }
        function cleanupTestCase() { UnitTheme.reset(); }

        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++) for (const child of found[i].children || []) found.push(child);
            return found;
        }
        function shown(item) {
            for (let at = item; at !== null; at = at.parent) if (!at.visible) return false;
            return true;
        }
        function paged(width) {
            const page = createTemporaryObject(pageComponent, root, { width: width });
            compare(UnitTheme.override({ motion: { scale: 0 } }), "ok");
            page.one.rows = root.lineRows(3);
            page.several.rows = [{ key: "a", text: "Claude Code", secondary: "Jarvis default", remove: root.removal("Claude Code", true) },
                { key: "b", text: "OpenAI", secondary: "opus", remove: root.removal("OpenAI", true) }];
            page.plain.rows = [
                { key: "recipes", text: "Recipes", iconName: "folder-sync", status: "Up to date", statusTone: "success", remove: root.removal("Recipes", true) },
                { key: "photos", text: "Photos", iconName: "folder-sync", menu: [{ key: "up", text: "Move up", name: "Move Photos up", iconName: "arrow-up" }], remove: root.removal("Photos", true) },
                { key: "music", text: "Music", iconName: "folder-sync", actions: [{ key: "check", text: "Check", name: "Check Music", confirm: true, question: "This uses some of your limit." }] }
            ];
            verify(renderedFrame(page), "the page draws its lists");
            return page;
        }
        function units(list) { return descendants(list).filter(item => item.modelData !== undefined && item.removal !== undefined && item.run !== undefined).sort((a, b) => a.index - b.index); }
        function crossOf(unit) { return descendants(unit).find(item => item instanceof IconButton && item.iconName === "x" && shown(item)); }
        function fieldsOf(unit) { return descendants(unit).filter(item => item instanceof SettingField && shown(item)); }
        function inputOf(field) { return descendants(field).find(item => item instanceof TextField); }
        function addOf(list) { return descendants(list).find(item => item.objectName === "entryAdd"); }
        function box(item) {
            const at = item.mapToItem(root, 0, 0);
            return { x: at.x, y: at.y, right: at.x + item.width, bottom: at.y + item.height };
        }
        // The hairlines a list draws, by where they stand on the page.
        function linesOf(list) { return descendants(list).filter(item => item instanceof Divider && shown(item)).map(item => box(item).y).sort((a, b) => a - b); }

        function test_an_entry_holds_all_its_parts_data() {
            return [{ tag: "one field at 700", width: 700, list: "one" }, { tag: "one field at 1900", width: 1900, list: "one" },
                { tag: "several fields at 700", width: 700, list: "several" }, { tag: "several fields at 1900", width: 1900, list: "several" }];
        }
        function test_an_entry_holds_all_its_parts(data) {
            const page = paged(data.width);
            const list = page[data.list];
            if (data.list === "several") {
                compare(units(list).map(unit => fieldsOf(unit).length), [0, 0], "a closed entry shows no field");
                mouseClick(descendants(units(list)[0]).find(item => item instanceof NavigationRow));
                verify(renderedFrame(page));
                compare(units(list).map(unit => fieldsOf(unit).length), [3, 0], "a click opens the entry's own fields");
            }
            const edge = box(crossOf(units(list)[0])).right;
            for (const unit of units(list)) {
                const whole = box(unit);
                const cross = crossOf(unit);
                for (const part of fieldsOf(unit).map(field => inputOf(field)).concat([cross])) {
                    const inside = box(part);
                    verify(inside.x >= whole.x && inside.right <= whole.right && inside.y >= whole.y && inside.bottom <= whole.bottom,
                        unit.modelData + ": a control stands inside its entry: " + JSON.stringify([inside, whole]));
                }
                compare(box(cross).right, edge, "every cross ends on one edge");
                compare(box(cross).right - cross.glyphEnd, whole.right - Theme.listItem.paddingX, "its glyph ends at the entry's side room");
            }
            if (data.list === "one") {
                verify(units(list)[0].height <= Theme.row.height + 2 * Theme.groupList.paddingY, "an entry of one field is one line: " + units(list)[0].height);
                verify(box(inputOf(fieldsOf(units(list)[0])[0])).right < box(crossOf(units(list)[0])).x, "the field ends before the cross");
            }
            // One line under each entry, on its bottom edge, and none between
            // two of its own lines.
            compare(linesOf(list), units(list).map(unit => box(unit).bottom), "each hairline stands on an entry's bottom edge");
        }

        // Their divider is every entry's, and the row they stand under keeps
        // the room above the first and below the last.
        function test_attached_entries_share_their_rows_edges() {
            const list = createTemporaryObject(attachedComponent, root).list;
            verify(renderedFrame(list));
            const [first, second, last] = units(list).map(unit => box(unit));
            compare(linesOf(list), [first, second].map(unit => unit.bottom + Theme.groupList.paddingY));
            compare([first.x, first.y, last.right, last.bottom], [box(list).x, box(list).y, box(list).right, box(list).bottom]);
        }

        // Down one page, every list's controls end in one column.
        function test_every_form_shares_one_control_column_and_even_room_data() { return [{ tag: "700", width: 700 }, { tag: "1900", width: 1900 }]; }
        function test_every_form_shares_one_control_column_and_even_room(data) {
            const page = paged(data.width);
            page.plain.rows = page.plain.rows.concat([{ key: "layout", text: "German", secondary: "No dead keys", iconName: "keyboard",
                menu: [{ key: "up", text: "Move up", name: "Move German up", iconName: "arrow-up" }], remove: root.removal("German", true) }]);
            const keys = createTemporaryObject(attachedComponent, root, { width: page.one.width });
            verify(renderedFrame(page));
            verify(renderedFrame(keys));
            const seen = [];
            for (const list of [page.one, page.several, page.plain, keys.list]) {
                for (const unit of units(list)) {
                    const control = unit.control;
                    if (control === null) continue;
                    seen.push(control.iconName);
                    compare(control.mapToItem(list, control.width - control.glyphEnd, 0).x, list.width - Theme.listItem.paddingX, unit.modelData + ": its control's glyph ends in the column");
                    const name = displayedTextItems(unit).find(item => shown(item));
                    const middle = item => item.mapToItem(unit, 0, 0).y + item.height / 2;
                    // A field's label stands by its capitals, 2.5 px off its line's middle.
                    if (list !== keys.list) fuzzyCompare(middle(control), middle(name), 3, unit.modelData + ": its control stands on its name's line");
                }
                if (list !== keys.list) for (const unit of units(list)) fuzzyCompare(unit.inkAbove, unit.inkBelow, 1, unit.modelData + ": the room above and below its ink");
            }
            compare([seen.includes("x"), seen.includes("ellipsis")], [true, true], "the lists show both controls");
        }

        function test_the_cross_names_its_entry_and_wakes_under_the_pointer() {
            const page = paged(700);
            const cross = crossOf(units(page.one)[1]);
            compare(cross.Accessible.name, "Remove Studio 2");
            const tip = descendants(cross).concat(Array.from(cross.data)).find(item => item instanceof Tooltip);
            compare(tip.text, "Remove Studio 2");
            const glyph = descendants(cross).find(item => item instanceof Icon);
            verify(Qt.colorEqual(glyph.color, Theme.color.textMuted), "at rest the cross is muted");
            cross.forceActiveFocus(Qt.TabFocusReason);
            tryVerify(() => Qt.colorEqual(glyph.color, Theme.button.variant.ghost.foreground), 1000, "the keyboard gives it full ink");
            compare(cross.activeFocusOnTab, true, "it is a Tab stop");
        }

        function test_actions_on_a_multifield_entry() {
            const page = paged(700);
            const actions = [{ key: "connect", text: "Connect", name: "Connect to Studio" },
                { key: "check", text: "Check", name: "Check Studio", confirm: true }];
            page.several.rows = [{ key: "studio", text: "Studio", secondary: "One screen", actions,
                remove: root.removal("Studio", true) }];
            page.contentY = page.several.mapToItem(page.contentItem, 0, 0).y;
            verify(renderedFrame(page));
            const unit = units(page.several)[0];
            const links = () => descendants(unit).filter(item => item instanceof RowAction && shown(item));
            compare(links().map(item => item.Accessible.name), actions.map(action => action.name));
            compare(fieldsOf(unit).length, 0);
            mouseClick(links()[0]);
            compare(root.acts, [["studio", "connect"]]);
            compare(fieldsOf(unit).length, 0);
            links()[1].forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(root.asked.length, 1);
            root.asked[0].answer(true);
            compare(root.acts, [["studio", "connect"], ["studio", "check"]]);
            unit.start();
            verify(renderedFrame(page));
            compare(fieldsOf(unit).length, 3);
            compare(links().length, 2);
            mouseClick(crossOf(unit));
            compare(root.asked[1].title, "Remove Studio?");
            compare(root.acts.length, 2);
        }

        function test_more_actions_share_one_menu_with_remove_last() {
            const page = paged(700);
            const [recipes, photos, music] = units(page.plain);
            compare([crossOf(recipes) !== undefined, crossOf(photos), crossOf(music)], [true, undefined, undefined]);
            const menu = descendants(photos).find(item => item instanceof Menu);
            compare(menu.items().map(item => [item.text, item.iconName]), [["Move up", "arrow-up"], ["Remove", ""]]);
            compare(photos.control.label, "More actions for Photos");
            compare(music.control, null, "an entry that stays offers nothing at its end");
            menu.items()[0].triggered();
            compare([root.acts, root.asked.length], [[["photos", "up"]], 0], "an action that needs no question runs at once");
            menu.items()[1].triggered();
            compare([root.acts.length, root.asked.map(question => question.title)], [1, ["Remove Photos?"]]);
        }

        // The question names the entry, puts Cancel in focus and carries a
        // body only where the action has one.
        function test_an_action_asks_with_cancel_in_focus() {
            const page = paged(700);
            page.contentY = page.plain.mapToItem(page.contentItem, 0, 0).y;
            mouseClick(crossOf(units(page.plain)[0]));
            mouseClick(descendants(units(page.plain)[2]).find(item => item instanceof Button && item.text === "Check"));
            compare(root.asked.map(question => [question.title, question.message]), [["Remove Recipes?", ""], ["Check Music?", "This uses some of your limit."]]);
            for (const question of root.asked)
                compare(question.actions.map(action => [action.role, action.focused === true]), [["accept", false], ["cancel", true]]);
            compare(root.asked.map(question => question.actions[0].label), ["Remove", "Check"]);
            compare(root.asked.map(question => question.actions[0].variant), ["danger", "primary"]);
            compare(root.acts, [], "nothing runs before the answer");
        }

        function test_removing_an_entry_keeps_the_place_and_the_keyboard_beside_it_data() {
            return [
                { tag: "pointer, in the middle", count: 12, remove: 5, next: 5, key: false, accept: true },
                { tag: "key, in the middle", count: 12, remove: 5, next: 5, key: true, accept: true },
                { tag: "key, the last", count: 12, remove: 11, next: 10, key: true, accept: true },
                { tag: "key, the only one", count: 1, remove: 0, next: -1, key: true, accept: true },
                { tag: "cancel", count: 12, remove: 5, next: 5, key: true, accept: false }
            ];
        }
        function test_removing_an_entry_keeps_the_place_and_the_keyboard_beside_it(data) {
            const page = paged(600);
            page.height = 300;
            page.one.rows = root.lineRows(data.count);
            verify(renderedFrame(page));
            const cross = crossOf(units(page.one)[data.remove]);
            page.contentY = Math.max(0, Math.min(page.contentHeight - page.height, cross.mapToItem(page.contentItem, 0, 0).y - page.height / 2));
            const place = page.contentY;
            verify(place > 0, "the page is scrolled");
            if (data.key) {
                cross.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Space);
            } else {
                mouseClick(cross);
            }
            compare(root.asked.length, 1);
            compare(units(page.one).length, data.count, "nothing leaves before the answer");
            // The question's own surface takes the keyboard while it asks.
            root.forceActiveFocus();
            root.asked[0].answer(data.accept);
            compare(units(page.one).length, data.accept ? data.count - 1 : data.count);
            verify(renderedFrame(page), "the page draws the list after the answer");
            compare(page.contentY, place, "the page stays where it was");
            const beside = data.next === -1 ? addOf(page.one) : crossOf(units(page.one)[data.next]);
            verify(beside.activeFocus, "the keyboard lands beside the removed entry");
            compare(beside === cross, !data.accept, "Cancel gives it back to the control that asked");
        }

        // A list the plugin publishes can drop the entry while its question
        // stands: there is nothing left to remove.
        function test_an_answer_for_an_entry_that_left_does_nothing() {
            const page = paged(700);
            mouseClick(crossOf(units(page.one)[1]));
            compare(root.asked.length, 1);
            page.one.rows = page.one.rows.filter(row => row.key !== "2");
            verify(renderedFrame(page));
            wait(0);
            root.asked[0].answer(true);
            compare([root.acts, units(page.one).length, page.one.activeFocus], [[], 2, true]);
        }

        // The entry that takes the place can lose its own control with the one
        // that left, as the last keyboard layout does: the keyboard goes on
        // to a control that stays.
        function test_the_keyboard_skips_a_control_that_leaves_too() {
            const page = paged(700);
            const [recipes, photos] = page.plain.rows;
            page.plain.rows = [recipes, photos];
            crossOf(units(page.plain)[0]).forceActiveFocus(Qt.TabFocusReason);
            page.plain.rows = [Object.assign({}, photos, { menu: [], remove: null })];
            verify(renderedFrame(page));
            wait(0);
            const held = root.Window.activeFocusItem;
            verify(held.activeFocusOnTab && held.width > 0 && !KeyNavLogic.contains(page.plain, held), "a Tab stop after the list holds the keyboard, not " + held);
        }

        function test_add_is_the_last_row_and_starts_the_new_entry_data() {
            return [{ tag: "one field", list: "one" }, { tag: "several fields", list: "several" }];
        }
        function test_add_is_the_last_row_and_starts_the_new_entry(data) {
            const page = paged(700);
            const list = page[data.list];
            const add = addOf(list);
            compare([add.iconName, add.activeFocusOnTab], ["plus", true]);
            const last = units(list)[units(list).length - 1];
            verify(box(add).y >= box(last).bottom, "Add stands under the last entry");
            add.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            const made = units(list)[units(list).length - 1];
            compare(made.modelData, "new");
            tryVerify(() => fieldsOf(made).length > 0 && inputOf(fieldsOf(made)[0]).activeFocus, 1000, "the keyboard is in the new entry's first field");
            const cross = crossOf(made);
            mouseClick(cross);
            compare(root.asked, [], "an entry that is still empty goes with no question");
        }

        function test_an_empty_list_shows_the_add_row_alone() {
            const page = paged(700);
            page.one.rows = [];
            verify(renderedFrame(page));
            compare(displayedTextItems(page.one).filter(item => shown(item)).map(item => displayedText(item)), ["Add hidden account"]);
            compare(linesOf(page.one), []);
            compare(page.one.height, addOf(page.one).height);
        }

        // A list the plugin publishes hands on new row objects: an open entry
        // stays open, and the text typed in it stays.
        function test_new_rows_keep_an_open_entry() {
            const page = paged(700);
            const unit = units(page.several)[1];
            mouseClick(descendants(unit).find(item => item instanceof NavigationRow));
            const input = inputOf(fieldsOf(unit)[1]);
            input.forceActiveFocus();
            input.text = "typed";
            page.several.rows = page.several.rows.map(row => Object.assign({}, row, { secondary: "sonnet" })).reverse();
            verify(renderedFrame(page));
            verify(units(page.several).some(item => item === unit), "the entry keeps its item");
            compare([inputOf(fieldsOf(unit)[1]) === input, input.text, input.activeFocus], [true, "typed", true]);
        }
    }
}
