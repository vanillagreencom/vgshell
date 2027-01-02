import QtQuick
import QtTest
import "../../shell/plugins/vgs.network" as Network
import "../../shell/plugins/vgs.network/NetworkLogic.js" as Logic

Item {
    id: root
    width: 640
    height: 720

    Component {
        id: joinForm
        Network.NetworkJoin { width: 480; height: implicitHeight }
    }

    TestCase {
        name: "networkJoin"
        when: windowShown

        function focusField(form, name) {
            const field = findChild(form, "network-join-" + name);
            verify(field !== null);
            field.forceActiveFocus();
            tryCompare(field, "activeFocus", true);
        }

        function typeField(form, name, value) {
            focusField(form, name);
            for (const character of value)
                keyClick(character);
        }

        function test_refused_join_clears_the_password_and_explains_the_missing_device() {
            const service = {
                startJoin() { return "refused: device=unavailable"; },
                cancelJoin() {}
            };
            Logic.attachService(service);
            try {
                const form = createTemporaryObject(joinForm, root, {
                    shell: {}, interfaceName: "wlan-test"
                });
                tryCompare(form.initialFocus, "activeFocus", true);
                typeField(form, "ssid", "testnet");
                typeField(form, "password", "fixturepass");
                keyClick(Qt.Key_Return);
                compare(form.pending, false);
                compare(form.result.kind, "unavailable");
                compare(findChild(form, "network-join-password").text, "");
                verify(form.notice.includes("Wi-Fi"));
                verify(form.notice.includes("reopen the join form"));
                verify(!form.notice.includes("fixturepass"));
            } finally {
                Logic.releaseService(service);
            }
        }

        function test_hidden_network_submits_the_selected_enterprise_method() {
            let sent = null;
            const service = {
                startJoin(request) { sent = request; return "ok"; },
                cancelJoin() {}
            };
            Logic.attachService(service);
            try {
                const form = createTemporaryObject(joinForm, root, {
                    shell: {}, interfaceName: "wlan-test"
                });
                tryCompare(form.initialFocus, "activeFocus", true);
                typeField(form, "ssid", "testnet");
                focusField(form, "security");
                keyClick(Qt.Key_Down);
                compare(form.enterprise, true);
                focusField(form, "method");
                keyClick(Qt.Key_Down);
                typeField(form, "identity", "testuser");
                typeField(form, "domain", "example.test");
                typeField(form, "password", "fixturepass");
                keyClick(Qt.Key_Return);
                verify(sent !== null);
                compare(sent.hidden, "yes");
                compare(sent.method, "ttls");
                compare(sent.name, "testnet");
                compare(sent.identity, "testuser");
                compare(sent.domain, "example.test");
            } finally {
                Logic.releaseService(service);
            }
        }
    }
}
