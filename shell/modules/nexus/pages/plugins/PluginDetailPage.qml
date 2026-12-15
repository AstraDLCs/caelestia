pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "../../common/PluginManifest.js" as Manifest
import "../../common/PluginCapabilities.js" as Capabilities
import "../../common/PluginCatalog.js" as Catalog
import "../../common/PluginTeam.js" as Team

PageBase {
    id: root

    readonly property var plugin: PluginLoader.pluginById(root.nState.selectedPluginId)
    readonly property var storeEntry: PluginStore.entryFor(root.nState.selectedPluginId)

    readonly property bool installed: root.plugin !== null
    readonly property bool fromStore: root.storeEntry !== null

    // The one record the page reads: the installed manifest when there is one, the store's row
    // otherwise, and an empty record when neither has the plugin. Both sides are normalised to
    // the same fields, so nothing below has to ask which of them answered.
    readonly property var facts: root.installed ? root.plugin : (root.fromStore ? root.storeEntry : Manifest.blank())

    // Where the record's files live: the folder it is installed in, or the branch of the store
    // its row was read from, whose paths are relative to the index.
    readonly property string localBase: root.installed ? root.facts.path : ""
    readonly property string remoteBase: root.installed ? "" : PluginStore.rawBase + root.facts.path

    readonly property string name: root.facts.name === "" ? root.nState.selectedPluginId : root.facts.name
    readonly property string version: root.facts.version
    readonly property string description: root.facts.description
    readonly property string iconText: Manifest.iconText(root.facts.icon)
    readonly property string iconUrl: Manifest.iconUrl(root.facts.icon, root.localBase, root.remoteBase)
    readonly property string author: root.facts.authorName
    readonly property string preview: Manifest.mediaUrl(root.facts.mediaurl, root.localBase, root.remoteBase)
    readonly property var capabilities: root.facts.capabilities
    readonly property var unknownCapabilities: root.facts.unknownCapabilities
    readonly property bool official: root.facts.official
    readonly property var provenance: Team.mark(root.official)
    readonly property string origin: Team.originMark(root.facts.source)

    readonly property string typeName: {
        const type = root.facts.type;
        if (type === "kwineffect")
            return qsTr("KWin effect");
        if (type === "theme")
            return qsTr("Theme");
        if (type === "quickshell")
            return qsTr("QuickShell plugin");
        return "";
    }

    // A manifest written before categories existed leaves the store's row to say what it is.
    readonly property string category: root.facts.category !== "" ? root.facts.category : (root.fromStore ? root.storeEntry.category : "")

    readonly property string typeLine: {
        const parts = [];
        if (root.typeName !== "")
            parts.push(root.typeName);
        if (root.category !== "")
            parts.push(Catalog.categoryLabel(root.category));
        return parts.join(" · ");
    }

    readonly property var barWidgets: root.facts.barWidgets
    readonly property var backgroundWidgets: root.facts.backgroundWidgets
    readonly property var menuItems: root.facts.menuItems
    readonly property bool hasAdds: root.barWidgets.length > 0 || root.backgroundWidgets.length > 0 || root.menuItems.length > 0

    readonly property string license: root.facts.license
    readonly property string homepage: root.facts.homepage
    readonly property string repository: root.facts.repository
    readonly property var keywords: root.facts.keywords
    // The store's date is the store's, whether or not the plugin is installed.
    readonly property string updated: PluginStore.updatedFor(root.nState.selectedPluginId)
    readonly property string requiresShell: root.facts.shellCompat.min
    readonly property string updatedLabel: {
        const ms = Catalog.updatedMs(root.updated);
        return isNaN(ms) ? "" : Qt.formatDate(new Date(ms), "d MMM yyyy");
    }
    readonly property bool hasInformation: root.typeName !== "" || root.category !== "" || root.license !== "" || root.requiresShell !== "" || root.updatedLabel !== "" || root.repository !== "" || root.homepage !== "" || root.keywords.length > 0

    readonly property var gallerySources: {
        const sources = [];
        const add = url => {
            if (url !== "" && sources.indexOf(url) === -1)
                sources.push(url);
        };
        for (const shot of root.facts.screenshots)
            add(Manifest.mediaUrl(shot, root.localBase, root.remoteBase));
        add(root.preview);
        return sources;
    }

    readonly property string updateVersion: root.installed ? PluginStore.updateVersionFor(root.facts.id, root.facts.version) : ""
    readonly property string loadError: root.installed ? PluginLoader.errorFor(root.facts.id || root.facts.name) : ""

    // Install and update are the same act here: the store's row names the files to put on disk
    // and whether replacing them needs a restart. A page that has no row has nothing to run.
    function installFromStore(): void {
        if (root.fromStore)
            PluginStore.installPlugin(root.storeEntry.id, root.storeEntry.path, PluginStore.branch, root.storeEntry.restart);
    }

    function remove(): void {
        if (!root.installed)
            return;
        PluginStore.removePlugin(root.plugin.id);
        root.nState.closeSubPage();
    }

    title: root.name === "" ? qsTr("Plugin") : root.name

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        ConnectedRect {
            Layout.fillWidth: true
            first: true
            last: true
            implicitHeight: identity.implicitHeight + Tokens.padding.largeIncreased * 2

            ColumnLayout {
                id: identity

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Tokens.padding.largeIncreased
                spacing: Tokens.spacing.medium

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.medium

                    PluginIcon {
                        Layout.alignment: Qt.AlignTop
                        size: 72
                        radius: Tokens.rounding.large
                        iconUrl: root.iconUrl
                        iconText: root.iconText
                        glyphStyle: Tokens.font.icon.builders.large.weight(Font.Medium).build()
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            StyledText {
                                Layout.fillWidth: true
                                text: root.name
                                font: Tokens.font.title.large
                                color: Colours.palette.m3onSurface
                                wrapMode: Text.Wrap
                            }

                            StyledText {
                                visible: root.version !== ""
                                text: qsTr("Version %1").arg(root.version)
                                font: Tokens.font.label.medium
                                color: Colours.palette.m3onSurfaceVariant
                            }

                            Badge {
                                Layout.alignment: Qt.AlignVCenter
                                text: root.provenance.text
                                icon: root.provenance.icon
                                prominent: root.provenance.prominent
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.author !== ""
                            text: qsTr("by %1").arg(root.author)
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.typeLine !== ""
                            text: root.typeLine
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: root.origin !== ""
                            text: root.origin
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignTop
                        spacing: Tokens.spacing.small

                        TextButton {
                            visible: root.installed && root.updateVersion !== ""
                            text: root.updateVersion !== "" ? qsTr("Update %1").arg(root.updateVersion) : ""
                            type: TextButton.Tonal
                            enabled: !PluginStore.installing
                            onClicked: root.installFromStore()
                        }

                        StyledSwitch {
                            visible: root.installed
                            checked: root.installed && root.facts.enabled
                            onToggled: checked ? consentDialog.enableWithConsent(root.plugin) : PluginLoader.setPluginEnabled(root.plugin.id, false)
                        }

                        TextButton {
                            visible: !root.installed
                            text: PluginStore.installingId === root.nState.selectedPluginId ? qsTr("Installing…") : qsTr("Install")
                            type: TextButton.Filled
                            enabled: !PluginStore.installing && root.fromStore
                            onClicked: root.installFromStore()
                        }
                    }
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.description !== ""
                    text: root.description
                    font: NexusStyle.secondaryFont
                    color: Colours.palette.m3onSurfaceVariant
                    wrapMode: Text.Wrap
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.provenance.detail
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                    wrapMode: Text.Wrap
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.installed && root.facts.restart
                    text: qsTr("Installing this plugin restarts the shell. Switching it on and off does not.")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3outline
                    wrapMode: Text.Wrap
                }

                StyledText {
                    Layout.fillWidth: true
                    visible: root.installed && root.facts.type === "kwineffect"
                    text: qsTr("This is a KWin effect: the switch loads its settings front-end, not the effect itself.")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3outline
                    wrapMode: Text.Wrap
                }

                StyledRect {
                    Layout.fillWidth: true
                    visible: root.loadError !== ""
                    implicitHeight: failure.implicitHeight + Tokens.padding.medium * 2
                    radius: Tokens.rounding.medium
                    color: Colours.palette.m3errorContainer

                    RowLayout {
                        id: failure

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.margins: Tokens.padding.medium
                        spacing: Tokens.spacing.small

                        MaterialIcon {
                            Layout.alignment: Qt.AlignTop
                            text: "error"
                            color: Colours.palette.m3onErrorContainer
                            fontStyle: Tokens.font.icon.medium
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            StyledText {
                                Layout.fillWidth: true
                                text: qsTr("This plugin is switched on but did not load")
                                font: Tokens.font.body.medium
                                color: Colours.palette.m3onErrorContainer
                                wrapMode: Text.Wrap
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.loadError
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onErrorContainer
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }

        PluginGallery {
            Layout.fillWidth: true
            sources: root.gallerySources
        }

        SettingsSection {
            Layout.fillWidth: true
            visible: root.hasAdds
            title: qsTr("What it adds")

            Repeater {
                model: root.barWidgets

                delegate: SettingsRow {
                    required property var modelData

                    icon: modelData.icon || "widgets"
                    label: modelData.name || modelData.id
                    subtext: qsTr("Bar widget")
                }
            }

            Repeater {
                model: root.backgroundWidgets

                delegate: SettingsRow {
                    required property var modelData

                    icon: "wallpaper"
                    label: modelData.name || modelData.id
                    subtext: qsTr("Desktop widget")
                }
            }

            Repeater {
                model: root.menuItems

                delegate: SettingsRow {
                    required property var modelData

                    icon: modelData.icon ? modelData.icon : "menu"
                    label: modelData.label || modelData.id
                    subtext: modelData.target === "both" ? qsTr("Right-click menu and launcher") : (modelData.target === "launcher" ? qsTr("Launcher") : qsTr("Right-click menu"))
                }
            }
        }

        SettingsSection {
            Layout.fillWidth: true
            title: qsTr("What it can reach")

            SettingsRow {
                first: true
                last: root.capabilities.length === 0 && root.unknownCapabilities.length === 0
                icon: "shield"
                label: root.capabilities.length === 0 ? qsTr("Full access") : qsTr("%1 declared").arg(root.capabilities.length)
                subtext: root.capabilities.length === 0
                    ? qsTr("It declares nothing, so it can do anything this session can. Install plugins you trust.")
                    : qsTr("Only what is listed here is offered through the documented plugin API.")
                wrapSubtext: true
            }

            Repeater {
                model: root.capabilities

                delegate: SettingsRow {
                    required property string modelData
                    required property int index

                    last: root.unknownCapabilities.length === 0 && index === root.capabilities.length - 1
                    icon: "check"
                    label: Capabilities.label(modelData)
                    subtext: Capabilities.detail(modelData)
                    wrapSubtext: true
                }
            }

            Repeater {
                model: root.unknownCapabilities

                delegate: SettingsRow {
                    required property string modelData
                    required property int index

                    last: index === root.unknownCapabilities.length - 1
                    icon: "help"
                    label: modelData
                    subtext: qsTr("This shell is too old to grant it. Update Caelestia to use this part of the plugin.")
                    wrapSubtext: true
                }
            }
        }

        SettingsSection {
            Layout.fillWidth: true
            visible: root.hasInformation
            title: qsTr("Information")

            SettingsRow {
                first: true
                visible: root.version !== ""
                icon: "tag"
                label: qsTr("Version")
                readout: root.version
            }

            SettingsRow {
                visible: root.typeName !== ""
                icon: "category"
                label: qsTr("Type")
                readout: root.typeName
            }

            SettingsRow {
                visible: root.category !== ""
                icon: "label"
                label: qsTr("Category")
                readout: Catalog.categoryLabel(root.category)
            }

            SettingsRow {
                visible: root.license !== ""
                icon: "gavel"
                label: qsTr("License")
                readout: root.license
            }

            SettingsRow {
                visible: root.requiresShell !== ""
                icon: "verified_user"
                label: qsTr("Requires Caelestia")
                readout: root.requiresShell === "" ? "" : qsTr("%1 or newer").arg(root.requiresShell)
            }

            SettingsRow {
                visible: root.updatedLabel !== ""
                icon: "schedule"
                label: qsTr("Updated")
                readout: root.updatedLabel
            }

            SettingsRow {
                visible: root.repository !== ""
                icon: "code"
                label: qsTr("Repository")
                subtext: root.repository
                rowClickable: true
                rowActivatable: true
                wrapSubtext: true
                onClicked: Qt.openUrlExternally(root.repository)
            }

            SettingsRow {
                visible: root.homepage !== ""
                icon: "home"
                label: qsTr("Homepage")
                subtext: root.homepage
                rowClickable: true
                rowActivatable: true
                wrapSubtext: true
                onClicked: Qt.openUrlExternally(root.homepage)
            }

            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: Tokens.padding.largeIncreased
                Layout.rightMargin: Tokens.padding.largeIncreased
                Layout.topMargin: Tokens.spacing.small
                Layout.bottomMargin: Tokens.spacing.small
                visible: root.keywords.length > 0
                spacing: Tokens.spacing.extraSmall

                Repeater {
                    model: root.keywords

                    delegate: StyledRect {
                        id: keywordChip

                        required property string modelData

                        width: implicitWidth
                        height: implicitHeight
                        implicitWidth: keywordLabel.implicitWidth + Tokens.padding.small * 2
                        implicitHeight: keywordLabel.implicitHeight + Tokens.padding.extraSmall
                        radius: Tokens.rounding.small
                        color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

                        StyledText {
                            id: keywordLabel

                            anchors.centerIn: parent
                            text: keywordChip.modelData
                            font: Tokens.font.label.small
                            color: Colours.palette.m3onSurfaceVariant
                        }
                    }
                }
            }
        }

        SettingsSection {
            Layout.fillWidth: true
            visible: root.installed && root.facts.settingsCount > 0
            title: qsTr("Settings")

            PluginSettingsForm {
                id: form

                Layout.fillWidth: true
                pluginId: root.installed ? root.facts.id : ""
            }
        }

        SettingsSection {
            Layout.fillWidth: true
            visible: root.installed
            title: qsTr("Manage")

            SettingsRow {
                first: true
                last: false
                icon: "restart_alt"
                label: qsTr("Restart Shell")
                subtext: qsTr("Runs the shell again from disk. Needed after editing a plugin's files; switching one on and off is already live.")
                rowClickable: true
                rowActivatable: true
                onClicked: PluginLoader.restartShell()
            }

            SettingsRow {
                first: false
                last: !root.installed || root.facts.settingsCount === 0
                visible: root.installed && root.facts.settingsCount > 0
                icon: "restore"
                label: qsTr("Reset settings")
                subtext: qsTr("Puts every setting back to the value the plugin declares.")
                rowClickable: true
                rowActivatable: true
                onClicked: form.resetAll()
            }

            SettingsRow {
                first: false
                last: true
                icon: "delete"
                iconColour: Colours.palette.m3error
                label: qsTr("Remove")
                subtext: qsTr("Deletes the plugin folder")
                rowClickable: true
                rowActivatable: true
                onClicked: removeDialog.open()
            }
        }
        PluginConsentDialog {
            id: consentDialog
        }

        NexusDialog {
            id: removeDialog

            destructive: true
            title: qsTr("Remove %1?").arg(root.name)
            message: qsTr("This deletes the plugin folder from disk. Its settings are kept, so installing it again brings them back.")
            confirmText: qsTr("Remove")
            onConfirmed: root.remove()
        }
    }
}