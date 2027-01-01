import QtQuick
import QtTest
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.packages" as Packages

Item {
    id: root
    width: 640
    height: 640

    property var plugins: []
    property string command: ""
    readonly property var manager: ({
        plugins: root.plugins,
        packageReview: { command: root.command },
        packageReviewAgents: []
    })

    Packages.Pane {
        id: pane
        shell: ({ manager: root.manager })
        width: root.width
    }

    UnitCase {
        name: "PackagesPane"
        when: windowShown

        function test_removed_update_field_leaves_with_its_schema() {
            const spec = { page: "vgs.packages", type: "number", label: "Check every",
                presets: [{ value: 60, label: "One minute" }] };
            const row = { id: "vgs.updates", enabled: true, fieldRows: [{ key: "interval" }],
                schema: { interval: spec }, settings: { interval: 60 }, withheldFields: [],
                fieldProblems: {}, settingChoices: {} };
            root.plugins = [row];
            tryVerify(() => pane.editors.some(field => field.key === "interval"));
            const editor = pane.editors.find(field => field.key === "interval");
            tryVerify(() => editor.numeric && editor.visible);
            const review = pane.editors.find(field => field.key === "command");
            compare(review.spec.info, "");
            root.command = "review";
            verify(review.spec.info !== "");
            root.plugins = [Object.assign({}, row, { schema: {}, settings: {}, fieldRows: [] })];
            tryVerify(() => pane.editors.every(field => field.key !== "interval"));
            root.command = "";
            compare(review.spec.info, "");
            root.plugins = [row];
            tryVerify(() => pane.editors.some(field => field.key === "interval" && field.numeric));
            root.plugins = [];
            tryVerify(() => pane.editors.every(field => field.key !== "interval"));
        }
    }
}
