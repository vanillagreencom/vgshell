import QtQuick
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.settings"

// A Settings list field (ListField) over the shared EntryList: each item is
// named by the first field of the entry's summary, reads the others under it
// and opens its declared fields, and never shows its storage key, the `name` the field writes for
// it. Remove sends the list without that item once its question is
// answered, and an edit sends the list with that item's field changed.
// Add keys a new item by the lowest whole number no item names, and
// the list it sends is one the manager's judge accepts and writes as a list.
Item {
    id: root
    width: 1100
    height: 800

    property var writes: []
    property var refusals: []
    property var written: []
    property var asked: []

    // The plugin the field belongs to, as the manager's judge reads it.
    function manifest() {
        return {
            id: "acme.unit",
            schema: {
                pairs: {
                    type: "list",
                    label: "Pairs",
                    noun: "pair",
                    summary: ["kind", "wide", "size"],
                    items: {
                        kind: { type: "string", label: "Kind", presets: [{ value: "a", label: "Alpha" }, { value: "b", label: "Beta" }] },
                        wide: { type: "boolean", label: "Wide" },
                        size: { type: "string", label: "Size", presets: [{ value: "", label: "Any size" }], allowCustom: true }
                    },
                    defaults: { kind: "a", wide: false, size: "" }
                }
            }
        };
    }

    ListField {
        id: list
        width: 480
        pluginId: "acme.unit"
        key: "pairs"
        spec: root.manifest().schema.pairs
        value: [{ name: "7", kind: "a", wide: false, size: "" }, { name: "9", kind: "b", wide: true, size: "" }]
        // Plugins.writeSetting judges the value the page relays from this
        // signal with PluginLogic.settingRefusal before it writes it with
        // PluginLogic.withSetting.
        onAsked: question => root.asked = root.asked.concat([question])
        onApply: v => {
            root.writes = root.writes.concat([v]);
            root.refusals = root.refusals.concat([PluginLogic.settingRefusal(root.manifest(), "pairs", v)]);
            root.written = root.written.concat([Array.isArray(PluginLogic.withSetting({}, root.manifest(), "pairs", v, {}).plugins[0].pairs)]);
        }
    }

    UnitCase {
        name: "listfield"
        when: windowShown

        function init() {
            root.asked = [];
            root.writes = [];
            root.refusals = [];
            root.written = [];
            list.width = 480;
            // A new list builds new items, each closed.
            list.value = [];
            list.value = [{ name: "7", kind: "a", wide: false, size: "" }, { name: "9", kind: "b", wide: true, size: "" }];
        }

        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children || []) found.push(child);
            return found;
        }
        function shown(item) {
            for (let at = item; at !== null; at = at.parent) if (!at.visible) return false;
            return true;
        }
        function units() { return descendants(list).filter(item => item.modelData !== undefined && item.removal !== undefined && item.run !== undefined).sort((a, b) => a.index - b.index); }
        function heads() { return units().map(unit => descendants(unit).find(item => item instanceof NavigationRow)); }
        function crossOf(unit) { return descendants(unit).find(item => item instanceof IconButton && item.iconName === "x" && shown(item)); }
        function addOf() { return descendants(list).find(item => item.objectName === "entryAdd"); }
        function fields(unit) { return descendants(unit).filter(child => child instanceof SettingField && shown(child)); }

        function test_an_item_reads_what_was_chosen_and_opens_its_fields() {
            compare(heads().map(head => [head.text, head.secondary]), [["Alpha", "Any size"], ["Beta", "Wide, Any size"]]);
            for (const unit of units()) {
                compare(fields(unit), [], "a closed item draws no field");
                mouseClick(heads()[unit.index]);
                compare(fields(unit).map(field => field.key), ["kind", "wide", "size"], "item " + unit.modelData + " opens its declared fields");
                const texts = displayedTextItems(unit).filter(child => shown(child)).map(label => displayedText(label));
                compare(texts.filter(text => text === "7" || text === "9"), [], "item " + unit.modelData + " draws no storage key");
                compare(descendants(unit).filter(item => item instanceof Divider && shown(item)), [], "no line divides an item's own fields");
            }
            compare(units().map(unit => crossOf(unit).label), ["Remove Alpha", "Remove Beta"]);
        }

        function test_remove_sends_the_list_without_its_item_once_answered() {
            mouseClick(crossOf(units()[1]));
            compare([root.writes.length, root.asked.map(question => question.title)], [0, ["Remove Beta?"]]);
            root.asked[0].answer(true);
            compare(root.writes, [[{ name: "7", kind: "a", wide: false, size: "" }]]);
            // The first item still holds what a new one holds.
            mouseClick(crossOf(units()[0]));
            compare(root.asked.length, 1, "an item nobody has filled asks nothing");
            compare(root.writes[1], [{ name: "9", kind: "b", wide: true, size: "" }]);
        }

        // Typed text nothing has saved goes with the item, so it asks.
        function test_typed_text_makes_an_unfilled_item_ask() {
            mouseClick(heads()[0]);
            const size = fields(units()[0])[2];
            size.chooseCustom();
            const input = descendants(size).find(item => item instanceof TextField && shown(item));
            input.forceActiveFocus();
            input.text = "A4";
            mouseClick(crossOf(units()[0]));
            compare([root.writes, root.asked.map(question => question.title)], [[], ["Remove Alpha?"]]);
        }

        // An item's key can name another item once the list changed under
        // its question: the answer removes only what it named.
        function test_an_answer_removes_only_the_item_it_named() {
            mouseClick(crossOf(units()[1]));
            list.value = [{ name: "9", kind: "a", wide: true, size: "" }];
            root.asked[0].answer(true);
            compare([root.asked[0].title, root.writes], ["Remove Beta?", []]);
        }

        function test_an_edit_sends_the_item_with_its_field_changed() {
            mouseClick(heads()[1]);
            fields(units()[1])[1].apply(false);
            compare(root.writes, [[{ name: "7", kind: "a", wide: false, size: "" }, { name: "9", kind: "b", wide: false, size: "" }]]);
        }

        function test_add_keys_the_new_item_by_the_lowest_free_number() {
            list.value = [{ name: "1", kind: "a", wide: false, size: "" }, { name: "3", kind: "b", wide: true, size: "" }];
            compare(addOf().text, "Add pair");
            mouseClick(addOf());
            compare(root.writes.length, 1);
            compare(root.writes[0][2], { name: "2", kind: "a", wide: false, size: "" });
        }

        function test_add_sends_a_list_the_manager_judge_accepts() {
            compare(addOf().text, "Add pair");
            mouseClick(addOf());
            compare(root.refusals, [""]);
            compare(root.written, [true], "the manager writes a list");
        }
    }
}
