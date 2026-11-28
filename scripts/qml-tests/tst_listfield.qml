import QtQuick
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.settings"

// A Settings list field (ListField): each item shows its declared fields
// and its Remove, the trash mark alone, and never its storage key, the
// `name` the field writes for it. Remove sends the list without that item,
// stands `stack.inline` after the first field's value when there is room
// or below the item's fields otherwise. The list's values share the edges
// of the page's other inputs.
// Add still keys a new item by the lowest whole number no item names, and
// the list it sends is one the manager's judge accepts and writes as a list.
Item {
    id: root
    width: 1100
    height: 800

    property var writes: []
    property var refusals: []
    property var written: []

    // The plugin the field belongs to, as the manager's judge reads it.
    function manifest() {
        return {
            id: "acme.unit",
            schema: {
                pairs: {
                    type: "list",
                    label: "Pairs",
                    items: {
                        kind: { type: "string", label: "Kind", presets: [{ value: "a", label: "Alpha" }, { value: "b", label: "Beta" }] },
                        wide: { type: "boolean", label: "Wide" }
                    },
                    defaults: { kind: "a", wide: false }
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
        value: [{ name: "7", kind: "a", wide: false }, { name: "9", kind: "b", wide: true }]
        // Plugins.writeSetting judges the value the page relays from this
        // signal with PluginLogic.settingRefusal before it writes it with
        // PluginLogic.withSetting.
        onApply: v => {
            root.writes = root.writes.concat([v]);
            root.refusals = root.refusals.concat([PluginLogic.settingRefusal(root.manifest(), "pairs", v)]);
            root.written = root.written.concat([Array.isArray(PluginLogic.withSetting({}, root.manifest(), "pairs", v, {}).plugins[0].pairs)]);
        }
    }

    // A flat setting as wide as the list, as the page draws one beside it:
    // its select ends on the page's control edge.
    SettingField {
        id: flat
        y: 600
        width: list.width
        key: "sort"
        spec: ({ type: "string", label: "Sort", presets: [{ value: "a", label: "Alpha" }] })
        value: "a"
    }

    UnitCase {
        name: "listfield"
        when: windowShown

        function init() {
            UnitTheme.reset();
            root.writes = [];
            root.refusals = [];
            root.written = [];
            list.width = 480;
            list.value = [{ name: "7", kind: "a", wide: false }, { name: "9", kind: "b", wide: true }];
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
        function groups() {
            return descendants(list).filter(child => child.modelData !== undefined && child.modelData !== null && typeof child.modelData === "object" && typeof child.modelData.name === "string" && child.index !== undefined)
                .sort((a, b) => a.index - b.index);
        }
        function removes(group) { return descendants(group).filter(child => child instanceof RowAction && child.removesItem && shown(child)); }
        function fields(group) { return descendants(group).filter(child => child instanceof SettingField && shown(child)); }
        function select(item) { return descendants(item).find(child => child instanceof Select && shown(child)); }
        function box(item) {
            const at = item.mapToItem(root, 0, 0);
            return { x: at.x, y: at.y, right: at.x + item.width, centre: at.y + item.height / 2 };
        }

        function test_an_item_draws_its_fields_and_remove_and_no_storage_key() {
            tryCompare(groups(), "length", 2);
            for (const group of groups()) {
                compare(fields(group).map(field => field.key), ["kind", "wide"], "item " + group.modelData.name + " draws its declared fields");
                compare(removes(group).length, 1, "item " + group.modelData.name + " draws one Remove");
                const texts = displayedTextItems(group).filter(child => shown(child)).map(label => displayedText(label));
                compare(texts.filter(text => text.toLowerCase() === "name"), [], "item " + group.modelData.name + " draws no Name label");
                compare(texts.filter(text => text === "7" || text === "9"), [], "item " + group.modelData.name + " draws no storage key");
            }
        }

        function test_remove_sends_the_list_without_its_item() {
            tryCompare(groups(), "length", 2);
            const remove = removes(groups()[1])[0];
            compare(remove.Accessible.name, "Remove");
            mouseClick(remove);
            compare(root.writes.length, 1);
            compare(root.writes[0], [{ name: "7", kind: "a", wide: false }]);
        }

        function test_remove_keeps_the_fields_full_width_data() {
            return [
                { tag: "stacked rows", width: 280, start: 0, inputWidth: 280, below: true },
                { tag: "inline without trailing room", width: 480, start: 164, inputWidth: 316, below: true },
                { tag: "capped with trailing room", width: 1000, start: 164, inputWidth: 392, below: false }
            ];
        }
        function test_remove_keeps_the_fields_full_width(data) {
            list.width = data.width;
            tryCompare(groups(), "length", 2);
            for (const group of groups()) {
                const editors = fields(group);
                const value = select(editors[0]);
                verify(value !== undefined, "the first field draws its select");
                tryCompare(value, "width", data.inputWidth);
                compare(value.mapToItem(list, 0, 0).x, data.start);
                compare(box(value).right, box(select(flat)).right, "the list's field ends beside the flat setting");
                const remove = removes(group)[0];
                if (data.below) {
                    compare(remove.mapToItem(list, 0, 0).x, 0);
                    const last = editors[editors.length - 1];
                    verify(box(remove).y >= box(last).y + last.height + Theme.field.gap, "Remove stands below the last field");
                    verify(remove.y + remove.height <= group.height, "the item holds the action");
                } else {
                    compare(box(remove).x, box(value).right + Theme.stack.inline);
                    fuzzyCompare(box(remove).centre, box(value).centre, 1, "Remove centres on the first field");
                    verify(remove.x + remove.width <= group.width, "the trailing action fits inside the item");
                }
            }
        }

        function test_add_keys_the_new_item_by_the_lowest_free_number() {
            list.value = [{ name: "1", kind: "a", wide: false }, { name: "3", kind: "b", wide: true }];
            tryCompare(groups(), "length", 2);
            const add = descendants(list).find(child => child instanceof RowAction && child.text === "Add");
            mouseClick(add);
            compare(root.writes.length, 1);
            compare(root.writes[0][2], { name: "2", kind: "a", wide: false });
        }

        function test_add_sends_a_list_the_manager_judge_accepts() {
            tryCompare(groups(), "length", 2);
            const add = descendants(list).find(child => child instanceof RowAction && child.text === "Add");
            mouseClick(add);
            compare(root.refusals, [""]);
            compare(root.written, [true], "the manager writes a list");
        }
    }
}
