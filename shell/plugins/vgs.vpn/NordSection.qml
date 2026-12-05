import QtQuick
import qs.Commons
import qs.Ui
import "VpnLogic.js" as Logic

Section {
    id: root
    property var shell: null
    property bool showProfile: false
    required property Item overlayHost
    property real overlayCorner: 0
    property bool opened: false
    property string requestProblem: ""
    property string openId: ""
    property string openingProfile: ""
    property bool scopeChosen: false
    property int countryId: 0
    property int regionId: 0
    property int cityId: 0
    signal replied(string reply, string refusal)
    readonly property real dialogHeight: picker.item?.implicitHeight ?? 0
    readonly property var state: (shell === null ? null : shell.status.values.nordState)
        || { phase: "closed", problem: "", suggestionProblem: "", targetRefused: false }
    readonly property var schema: shell === null ? ({}) : shell.manifest.schema
    readonly property var profile: (shell === null ? null : shell.status.values.nordProfile)
        || { uuid: "", location: "", countryId: 0, problem: "" }
    readonly property var choices: shell === null || !Array.isArray(shell.status.values.nordProfiles) ? [] : shell.status.values.nordProfiles
    readonly property string saved: typeof shell?.settings?.nordProfile === "string" ? shell.settings.nordProfile : Logic.NORD_AUTOMATIC
    readonly property int profileIndex: choices.findIndex(row => row.value === (saved === "" ? Logic.NORD_NONE : saved))
    property var catalog: null
    readonly property var countries: catalog === null ? [] : Logic.nordChoices(catalog, []).rows
    readonly property var country: catalog === null ? null : catalog.rows.find(row => row.id === countryId) || null
    readonly property var regions: country === null || country.subdivisions.length === 0 ? [] : Logic.nordChoices(catalog, [countryId]).rows
    readonly property var cities: country === null ? [] : Logic.nordChoices(catalog, regions.length === 0 ? [countryId] : [countryId, regionId]).rows
    readonly property bool changing: state.phase === "changing"
    readonly property bool ready: cityId > 0 && cities.some(row => row.id === cityId) && !changing && !state.targetRefused
    readonly property string problem: opened && requestProblem !== "" ? requestProblem : state.problem || ""
    // The holder owns scrolling. Use its public reveal operation for the
    // whole card; focusing one field alone can leave the footer clipped.
    readonly property Item scrollHost: {
        for (let at = overlayHost; at !== null; at = at.parent)
            if (typeof at.reveal === "function") return at;
        return null;
    }
    function revealPicker() { if (opened && scrollHost !== null && picker.item !== null) scrollHost.reveal(picker.item); }
    onVisibleChanged: if (!visible) close(false)

    objectName: "vpn-nord-section"
    title: schema.nordProfile === undefined ? "" : schema.nordProfile.group
    function call(request) { return shell.ipc.call("nord", JSON.stringify(request)); }
    function chooseScope(country, region) {
        if (scopeChosen && countryId === country && regionId === region) return;
        scopeChosen = true;
        countryId = country;
        regionId = region;
        cityId = 0;
        call({ kind: "suggest", id: openId, countryId: country, regionId: region });
    }
    function chooseCity(city) {
        scopeChosen = true;
        cityId = city;
    }
    function show() {
        if (shell.requirements.missing.indexOf("curl") !== -1) {
            replied(shell.requirements.offer(["curl"]), "VGS could not open the tool install notice.");
            return;
        }
        countryId = 0;
        regionId = 0;
        cityId = 0;
        openId = String(root) + ":" + Date.now();
        openingProfile = profile.uuid;
        scopeChosen = false;
        const reply = call({ kind: "open", id: openId });
        replied(reply, "VGS could not open NordVPN locations.");
        if (reply !== "ok") return;
        opened = true;
        syncPicker();
    }
    function close(restore) {
        if (!opened) return;
        opened = false;
        catalog = null;
        call({ kind: "close", id: openId });
        replied("ok", "");
        if (restore !== false) Qt.callLater(() => { if (root !== null && root.visible) change.forceActiveFocus(Qt.TabFocusReason); });
    }
    function syncPicker() {
        if (!opened) return;
        if (state.phase === "done") { close(); return; }
        // Status copies a key on access. Snapshot the catalog once, rather
        // than copying and sorting it again when suggestion state changes.
        if (catalog === null && state.phase === "ready")
            catalog = { kind: "ready", rows: shell.status.values.nordCountries };
        if (catalog !== null && !scopeChosen && !state.targetRefused && profile.uuid === openingProfile) {
            const current = catalog.rows.find(row => row.id === profile.countryId);
            if (current !== undefined) {
                const city = current.cities.find(row => row.id === profile.cityId);
                countryId = current.id;
                regionId = city?.subdivision_id || 0;
                cityId = city?.id || 0;
            }
        }
        const city = state.suggestion;
        if (city && cityId === 0 && city.countryId === countryId && city.requestedRegion === regionId) {
            regionId = city.regionId;
            cityId = city.cityId;
        }
    }
    onStateChanged: syncPicker()
    onProfileChanged: syncPicker()
    Component.onDestruction: if (opened && shell !== null) call({ kind: "close", id: openId })

    Field {
        width: root.width
        visible: root.showProfile
        inline: true
        label: root.schema.nordProfile === undefined ? "" : root.schema.nordProfile.label
        info: root.schema.nordProfile === undefined ? "" : root.schema.nordProfile.info || ""
        Select {
            objectName: "vpn-nord-profile"
            model: root.choices
            textRole: "label"
            currentIndex: root.profileIndex
            placeholderText: "Profile unavailable"
            disabledReason: root.changing ? "Wait for the location change to finish." : ""
            Accessible.name: "NordVPN profile: " + currentText
            onActivated: index => {
                currentIndex = Qt.binding(() => root.profileIndex);
                root.replied(root.call({ kind: "profile", uuid: root.choices[index].value }), "VGS could not save the NordVPN profile.");
            }
        }
    }
    Field {
        width: root.width
        inline: true
        label: "Location"
        Column {
            width: parent.width
            spacing: Theme.field.gap
            Label {
                width: parent.width
                role: "value"
                textFormat: Text.PlainText
                text: root.profile.location || (root.profile.kind === "checking" ? "Finding location…" : root.profile.kind === "none" ? "No NordVPN profile" : "Location unknown")
                wrapMode: Text.Wrap
            }
            RowAction {
                id: change
                objectName: "vpn-nord-location"
                text: "Change location"
                disabledReason: root.profileIndex < 0 ? "This profile is no longer saved. Set another profile."
                    : root.profile.uuid === "" ? root.profile.kind === "checking" ? "Checking NordVPN profiles…" : root.profile.problem || "A NordVPN profile is required."
                    : root.changing ? "Wait for the location change to finish." : ""
                onClicked: root.show()
            }
        }
    }
    Callout {
        width: root.width
        visible: !root.opened && root.profile.problem !== ""
        tone: "warning"
        text: root.profile.problem
    }
    Callout {
        width: root.width
        visible: !root.opened && root.problem !== ""
        tone: "danger"
        text: root.problem
    }
    Loader {
        parent: root.overlayHost
        anchors.fill: parent
        active: root.opened
        visible: active
        // GlassSurface reads the overlay host's direct children.
        readonly property bool scrim: true
        readonly property bool overContent: active
        sourceComponent: Scrim {
            radius: root.overlayCorner
            onClicked: if (picker.item !== null) picker.item.takeFocus()
        }
    }
    Loader {
        id: picker
        parent: root.overlayHost
        active: root.opened
        z: 1
        anchors.horizontalCenter: parent.horizontalCenter
        // Keep the dialog beside the visible action in a scrolling body.
        readonly property real anchorY: change.mapToItem(parent, 0, change.height / 2).y
        y: Math.max(0, Math.min(parent.height - height, anchorY - height / 2))
        onYChanged: if (root.opened) Qt.callLater(root.revealPicker)
        onLoaded: Qt.callLater(() => {
            if (picker.item === null) return;
            root.revealPicker();
            picker.item.takeFocus();
        })
        sourceComponent: locationDialog
    }
    Component {
        id: locationDialog
        Dialog {
        objectName: "vpn-nord-picker"
        width: Math.min(implicitWidth, root.overlayHost.width)
        availableHeight: root.scrollHost === null ? root.overlayHost.height : root.scrollHost.height
        onHeightChanged: if (root.opened) Qt.callLater(root.revealPicker)
        title: "NordVPN location"
        initialFocus: countriesField
        tabItems: [countriesField, regionsField, citiesField]
        actions: [{ label: root.changing ? "Close" : "Cancel", role: "cancel" }, { label: "Change", role: "accept", enabled: root.ready }]
        onRejected: root.close()
        onAccepted: root.replied(root.call({ kind: "city", countryId: root.countryId, subdivisionId: root.regionId, cityId: root.cityId }), "VGS could not change the VPN location.")

        Label {
            width: parent.width
            visible: root.changing
            text: "Changing server…"
        }
        Callout {
            width: parent.width
            visible: root.problem !== ""
            tone: "danger"
            text: root.problem
        }
        Callout {
            width: parent.width
            visible: (root.state.suggestionProblem || "") !== ""
            tone: "warning"
            text: root.state.suggestionProblem || ""
        }
        Field {
            width: parent.width
            label: "Country"
            Select {
                id: countriesField
                objectName: "vpn-nord-country"
                searchable: true
                model: root.countries
                textRole: "name"
                currentIndex: model.findIndex(row => row.id === root.countryId)
                placeholderText: "Not set"
                emptyText: root.state.phase === "loading" ? "Loading…" : "Locations unavailable"
                disabledReason: root.changing ? "Wait for the location change to finish." : ""
                Accessible.name: "Country: " + currentText
                onActivated: index => { currentIndex = Qt.binding(() => model.findIndex(row => row.id === root.countryId)); root.chooseScope(model[index].id, 0); }
                }
            }
        Field {
            width: parent.width
            visible: root.regions.length > 0
            label: "Region or state"
            Select {
                id: regionsField
                objectName: "vpn-nord-region"
                model: root.regions
                textRole: "name"
                currentIndex: model.findIndex(row => row.id === root.regionId)
                placeholderText: "Not set"
                disabledReason: root.changing ? "Wait for the location change to finish." : ""
                Accessible.name: "Region or state: " + currentText
                onActivated: index => { currentIndex = Qt.binding(() => model.findIndex(row => row.id === root.regionId)); root.chooseScope(root.countryId, model[index].id); }
            }
        }
        Field {
            width: parent.width
            visible: root.country !== null && (root.regions.length === 0 || root.regionId > 0)
            label: "City"
            Select {
                id: citiesField
                objectName: "vpn-nord-city"
                model: root.cities
                textRole: "name"
                currentIndex: model.findIndex(row => row.id === root.cityId)
                placeholderText: "Not set"
                disabledReason: root.changing ? "Wait for the location change to finish." : ""
                Accessible.name: "City: " + currentText
                onActivated: index => { currentIndex = Qt.binding(() => model.findIndex(row => row.id === root.cityId)); root.chooseCity(model[index].id); }
            }
        }
        }
    }
    Connections {
        target: root.scrollHost
        function onHeightChanged() { if (root.opened) Qt.callLater(root.revealPicker); }
    }
}
