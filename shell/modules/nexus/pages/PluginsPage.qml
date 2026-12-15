pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "../common/PluginManifest.js" as Manifest
import "../common/PluginCapabilities.js" as Capabilities
import "../common/PluginCatalog.js" as Catalog

PageBase {
    id: root

    property int filter: 0
    property string query: ""
    property string sort: "official"
    property var activeChips: []

    readonly property int updateCount: PluginStore.updatesAvailable.length
    readonly property int installedCount: PluginLoader.plugins.length
    // What Browse lists, which is the store's plugins minus the installed ones - not the store's
    // count minus every installed plugin, since a plugin from a link is installed and nowhere
    // in the store.
    readonly property int availableCount: PluginStore.storePlugins.filter(entry => root.installedIds.indexOf(entry.id) === -1).length

    readonly property var filters: [
        { key: 0, label: qsTr("Browse"), count: root.availableCount },
        { key: 1, label: qsTr("Installed"), count: root.installedCount },
        { key: 2, label: qsTr("Updates"), count: root.updateCount }
    ]

    readonly property var sortModes: [
        { value: "official", label: qsTr("Official first"), icon: "verified" },
        { value: "updated", label: qsTr("Recently updated"), icon: "schedule" },
        { value: "name", label: qsTr("Name (A–Z)"), icon: "sort_by_alpha" }
    ]

    readonly property var installedIds: PluginLoader.plugins.map(plugin => plugin.id)
    readonly property var suspect: ShellHealth.suspect

    readonly property int columns: root.cappedWidth >= 640 ? 2 : 1

    // Browse is the catalogue: what can be installed that is not installed already. Installed
    // plugins belong to the Installed tab, and only the ones with an update to the Updates tab.
    readonly property var installedRows: {
        if (root.filter === 0)
            return [];
        const rows = [];
        for (const plugin of PluginLoader.plugins) {
            if (root.filter === 2 && PluginStore.updatesAvailable.indexOf(plugin.id) === -1)
                continue;
            if (!Catalog.matches(plugin, root.query))
                continue;
            rows.push(Object.assign({}, plugin, { updated: PluginStore.updatedFor(plugin.id) }));
        }
        return Catalog.sort(rows, root.sort);
    }

    readonly property var storeRows: {
        if (root.filter !== 0)
            return [];
        const out = [];
        for (const entry of PluginStore.storePlugins) {
            if (root.installedIds.indexOf(entry.id) !== -1)
                continue;
            if (!Catalog.matches(entry, root.query))
                continue;
            out.push(entry);
        }
        return Catalog.sort(Catalog.filter(out, root.activeChips), root.sort);
    }

    // Both sides of provenance, then one chip per category the catalogue actually uses.
    readonly property var facetChips: {
        const facets = Catalog.facets(PluginStore.storePlugins);
        const out = [];
        for (const id of facets.provenance)
            out.push({ id: id, label: id === "official" ? qsTr("Official") : qsTr("Community") });
        for (const id of facets.categories)
            out.push({ id: id, label: Catalog.categoryLabel(id) });
        return out;
    }

    readonly property bool hasRows: root.installedRows.length > 0 || root.storeRows.length > 0
    // Only when there is nothing to show yet. A reload that follows an update keeps the rows
    // that are already there, so its placeholders cannot be left behind on the page.
    readonly property bool pending: !root.hasRows && (!PluginLoader.loaded || PluginStore.loading)

    // What the page says when there is nothing to list, and what its one button does: one
    // block per state, so the icon, the sentence and the action cannot drift apart.
    readonly property var emptyState: {
        if (root.filter === 0 && PluginStore.error)
            return {
                icon: "error",
                alert: true,
                title: qsTr("The store could not be reached"),
                body: PluginStore.errorMessage,
                action: qsTr("Try again"),
                run: () => PluginStore.fetchIndex(PluginStore.branch)
            };
        if (root.filter === 0 && (root.query !== "" || root.activeChips.length > 0))
            return {
                icon: "search_off",
                alert: false,
                title: root.query !== "" ? qsTr("Nothing matches %1").arg(root.query) : qsTr("Nothing matches these filters"),
                body: qsTr("Try another search, or clear what you are looking for."),
                action: qsTr("Clear search"),
                run: () => root.clearSearchAndFilters()
            };
        if (root.filter === 1)
            return {
                icon: "extension_off",
                alert: false,
                title: qsTr("No plugins installed"),
                body: qsTr("Plugins you install from the store are listed here."),
                action: qsTr("Browse the store"),
                run: () => root.filter = 0
            };
        return {
            icon: root.filter === 2 ? "task_alt" : "extension_off",
            alert: false,
            title: root.filter === 2 ? qsTr("Everything is up to date") : qsTr("Everything in the store is installed"),
            body: "",
            action: "",
            run: null
        };
    }

    readonly property string sortLabel: {
        for (const mode of root.sortModes) {
            if (mode.value === root.sort)
                return mode.label;
        }
        return root.sortModes[0].label;
    }

    readonly property string metaText: {
        const count = root.storeRows.length;
        const noun = count === 1 ? qsTr("1 plugin") : qsTr("%1 plugins").arg(count);
        return noun + " · " + root.sortLabel;
    }

    function toggleChip(id): void {
        const next = root.activeChips.slice();
        const at = next.indexOf(id);
        if (at === -1)
            next.push(id);
        else
            next.splice(at, 1);
        root.activeChips = next;
    }

    function clearSearchAndFilters(): void {
        searchBar.text = "";
        root.query = "";
        root.activeChips = [];
    }

    function updatedText(value): string {
        const ms = Catalog.updatedMs(value);
        return isNaN(ms) ? "" : qsTr("Updated %1").arg(Qt.formatDate(new Date(ms), "d MMM"));
    }

    function cardMeta(entry): string {
        const parts = [];
        if (entry.category !== "")
            parts.push(Catalog.categoryLabel(entry.category));
        const when = root.updatedText(entry.updated);
        if (when !== "")
            parts.push(when);
        return parts.join(" · ");
    }

    function setEnabled(plugin, enabled): void {
        if (enabled)
            consentDialog.enableWithConsent(plugin);
        else
            PluginLoader.setPluginEnabled(plugin.id, false);
    }

    title: qsTr("Plugins")

    headerActions: [
        TextButton {
            text: PluginStore.updatingAll ? qsTr("Updating %1 of %2").arg(PluginStore.updateDone + 1).arg(PluginStore.updateTotal) : qsTr("Update all (%1)").arg(root.updateCount)
            type: TextButton.Filled
            visible: root.updateCount > 0 || PluginStore.updatingAll
            disabled: PluginStore.installing || PluginStore.updatingAll
            onClicked: PluginStore.updateAll()
        },
        TextButton {
            text: qsTr("Restart Shell")
            type: TextButton.Filled
            visible: PluginStore.restartRequired
            onClicked: PluginLoader.restartShell()
        }
    ]

    Component.onCompleted: {
        if (PluginStore.storePlugins.length === 0)
            PluginStore.fetchIndex(PluginStore.branch);
    }

    Item {
        visible: false

        Variants {
            id: sortVariants

            model: root.sortModes

            MenuItem {
                required property var modelData

                text: modelData.label
                icon: modelData.icon
                trailingIcon: modelData.value === root.sort ? "check" : ""
                value: modelData.value
            }
        }

        Menu {
            id: sortMenu

            attachTo: sortButton
            marginY: Tokens.spacing.small
            items: sortVariants.instances

            onItemSelected: item => {
                if (item && item.value)
                    root.sort = item.value;
            }
        }
    }

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            SearchBar {
                id: searchBar

                Layout.fillWidth: true
                placeholderText: qsTr("Search plugins")
                onTextChanged: root.query = text
            }

            IconButton {
                id: sortButton

                Layout.alignment: Qt.AlignVCenter
                isRound: true
                type: IconButton.Tonal
                icon: "sort"
                onClicked: sortMenu.expanded = !sortMenu.expanded
            }

            TextButton {
                Layout.alignment: Qt.AlignVCenter
                visible: root.filter === 0
                text: qsTr("Install from URL…")
                type: TextButton.Text
                onClicked: sourceDialog.openDialog()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            Repeater {
                model: root.filters

                delegate: ToggleButton {
                    required property var modelData

                    Layout.fillWidth: true
                    label: modelData.count > 0 ? qsTr("%1 (%2)").arg(modelData.label).arg(modelData.count) : modelData.label
                    icon: ""
                    iconSize: Tokens.font.body.small.pointSize
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.spacing.small
                    toggled: root.filter === modelData.key
                    onClicked: root.filter = modelData.key
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            // A chip narrows a catalogue, so it stays out of the way when there is nothing to
            // narrow - but never while something is narrowed, or the way back would be hidden.
            visible: root.filter === 0 && (root.storeRows.length > 0 || root.query !== "" || root.activeChips.length > 0)
            spacing: Tokens.spacing.small

            Repeater {
                model: root.facetChips

                delegate: FilterChip {
                    required property var modelData

                    label: modelData.label
                    selected: root.activeChips.indexOf(modelData.id) !== -1
                    onClicked: root.toggleChip(modelData.id)
                }
            }

            FilterChip {
                visible: root.activeChips.length > 0
                label: qsTr("Clear filters")
                onClicked: root.activeChips = []
            }
        }

        SettingsRow {
            Layout.fillWidth: true
            first: true
            last: true
            visible: PluginLoader.safeMode
            icon: "health_and_safety"
            iconColour: Colours.palette.m3primary
            label: qsTr("Plugin safe mode is active")
            subtext: root.suspect === null ? qsTr("Plugins are not loaded. Switch off the plugin that broke the shell, then turn plugins back on.") : qsTr("Plugins are not loaded. %1 was the last plugin switched on, so start there.").arg(root.suspect.name)
            wrapSubtext: true

            TextButton {
                text: qsTr("Turn plugins back on")
                type: TextButton.Tonal
                onClicked: ShellHealth.turnPluginsBackOn()
            }
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.pending && root.filter === 0
            columns: root.columns
            columnSpacing: Tokens.spacing.medium
            rowSpacing: Tokens.spacing.medium

            Repeater {
                model: 4

                delegate: StyledRect {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 164
                    radius: Tokens.rounding.large
                    color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)
                    opacity: 0.4
                }
            }
        }

        Repeater {
            model: root.pending && root.filter !== 0 ? (root.filter === 2 ? 2 : 3) : 0

            delegate: StyledRect {
                Layout.fillWidth: true
                implicitHeight: 78
                radius: Tokens.rounding.large
                color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 1)
                opacity: 0.4
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            visible: root.filter === 0 && root.storeRows.length > 0
            text: root.metaText
            font: Tokens.font.label.small
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }

        GridLayout {
            Layout.fillWidth: true
            visible: root.filter === 0 && root.storeRows.length > 0
            columns: root.columns
            columnSpacing: Tokens.spacing.medium
            rowSpacing: Tokens.spacing.medium

            Repeater {
                model: root.storeRows

                delegate: PluginCard {
                    required property var modelData

                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    title: modelData.name
                    version: modelData.version
                    description: modelData.description
                    author: modelData.authorName
                    official: modelData.official
                    iconText: Manifest.iconText(modelData.icon)
                    iconUrl: Manifest.iconUrl(modelData.icon, "", PluginStore.rawBase + modelData.path)
                    capabilities: modelData.capabilities
                    fullAccess: modelData.capabilities.length === 0
                    meta: root.cardMeta(modelData)
                    busy: PluginStore.installing && PluginStore.installingId === modelData.id
                    blocked: PluginStore.installing && PluginStore.installingId !== modelData.id
                    onActivated: root.nState.openPluginDetail(modelData.id)
                    onInstallRequested: PluginStore.installPlugin(modelData.id, modelData.path, PluginStore.branch, modelData.restart)
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: root.filter !== 0 && root.installedRows.length > 0
            spacing: Tokens.spacing.small

            Repeater {
                model: root.installedRows

                delegate: PluginRow {
                    required property var modelData

                    Layout.fillWidth: true
                    title: modelData.name
                    version: modelData.version
                    description: modelData.description
                    author: modelData.authorName
                    official: modelData.official
                    iconText: Manifest.iconText(modelData.icon)
                    iconUrl: Manifest.iconUrl(modelData.icon, modelData.path, "")
                    capabilitySummary: Capabilities.summary(modelData.capabilities)
                    fullAccess: modelData.capabilities.length === 0
                    isInstalled: true
                    enabled: modelData.enabled
                    updateVersion: PluginStore.updateVersionFor(modelData.id, modelData.version)
                    showTransition: root.filter === 2
                    error: PluginLoader.errorFor(modelData.id || modelData.name)
                    busy: PluginStore.installing && PluginStore.installingId === modelData.id
                    onActivated: root.nState.openPluginDetail(modelData.id)
                    onToggleRequested: value => root.setEnabled(modelData, value)
                    onUpdateRequested: PluginStore.installPlugin(modelData.id, modelData.path, PluginStore.branch, modelData.restart)
                }
            }
        }

        ConnectedRect {
            Layout.fillWidth: true
            visible: !root.pending && !root.hasRows
            first: true
            last: true
            implicitHeight: emptyState.implicitHeight + Tokens.padding.largeIncreased * 2

            RowLayout {
                id: emptyState

                anchors.fill: parent
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    Layout.alignment: Qt.AlignTop
                    text: root.emptyState.icon
                    fontStyle: Tokens.font.icon.large
                    color: root.emptyState.alert ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    StyledText {
                        Layout.fillWidth: true
                        text: root.emptyState.title
                        font: Tokens.font.title.medium
                        color: Colours.palette.m3onSurface
                        wrapMode: Text.Wrap
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.emptyState.body !== ""
                        text: root.emptyState.body
                        font: NexusStyle.secondaryFont
                        color: Colours.palette.m3onSurfaceVariant
                        wrapMode: Text.Wrap
                    }
                }

                TextButton {
                    visible: root.emptyState.action !== ""
                    text: root.emptyState.action
                    type: TextButton.Tonal
                    onClicked: root.emptyState.run()
                }
            }
        }

        PluginConsentDialog {
            id: consentDialog
        }

        PluginSourceDialog {
            id: sourceDialog
        }
    }
}