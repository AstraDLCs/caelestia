pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "updateModel.js" as UpdateModel

Item {
    id: root

    property double heldUntilMs: 0

    readonly property var identity: UpdateChecker.installedIdentity
    readonly property var newest: UpdateChecker.newestIdentity
    readonly property bool versionMode: UpdateChecker.versionSummaryMode
    readonly property bool known: root.versionMode ? (UpdateChecker.currentVersion !== "unknown" && UpdateChecker.currentVersion !== "") : (root.identity !== null && root.identity !== undefined)
    readonly property int behind: UpdateChecker.pendingCount

    readonly property string shortLabel: {
        if (root.versionMode)
            return UpdateChecker.currentVersion === "unknown" ? "" : UpdateChecker.currentVersion;
        if (root.identity !== null && root.identity !== undefined)
            return root.identity.short;
        return UpdateChecker.installedShort;
    }
    readonly property string subjectLabel: root.identity !== null && root.identity !== undefined ? root.identity.subject : ""
    readonly property double committedMs: root.versionMode ? 0 : (root.identity !== null && root.identity !== undefined ? root.identity.dateMs : 0)
    readonly property string newestShort: root.versionMode ? UpdateChecker.latestTag.replace(/^v/i, "") : (root.newest !== null && root.newest !== undefined ? root.newest.short : "")
    readonly property string newestSubject: root.newest !== null && root.newest !== undefined ? root.newest.subject : ""
    readonly property double newestMs: root.versionMode ? UpdateChecker.latestReleaseMs : (root.newest !== null && root.newest !== undefined ? root.newest.dateMs : 0)
    readonly property string commitUrl: root.identity !== null && root.identity !== undefined ? UpdateModel.commitUrl(root.identity.fullHash) : ""
    readonly property string compareUrl: root.identity !== null && root.identity !== undefined && root.newest !== null && root.newest !== undefined ? UpdateModel.compareUrl(root.identity.fullHash, root.newest.fullHash) : ""
    readonly property bool hasNewest: root.newestShort !== ""

    readonly property string distanceText: {
        if (UpdateChecker.localOffBranch && !root.versionMode)
            return qsTr("Not on %1").arg(UpdateChecker.currentBranch);
        if (root.hasNewest && UpdateChecker.hasUpdate)
            return root.versionMode ? qsTr("%1 is out").arg(root.newestShort) : (root.behind === 1 ? qsTr("1 commit behind") : qsTr("%1 commits behind").arg(root.behind));
        return root.known ? qsTr("Up to date") : qsTr("Build unknown");
    }
    readonly property bool distanceQuiet: !UpdateChecker.hasUpdate

    readonly property string newestText: root.hasNewest ? UpdateStatus.newestText() : ""

    readonly property string detailText: {
        const parts = [];
        if (root.versionMode) {
            if (root.committedMs > 0)
                parts.push(qsTr("Released %1").arg(root.ago(root.committedMs)));
            if (root.behind > 0)
                parts.push(root.behind === 1 ? qsTr("1 release behind") : qsTr("%1 releases behind").arg(root.behind));
            if (root.heldUntilMs > 0)
                parts.push(qsTr("Offered on %1").arg(Time.locale.toString(new Date(root.heldUntilMs), "ddd d MMM")));
            return parts.join(" · ");
        }
        if (root.identity !== null && root.identity !== undefined && root.committedMs > 0)
            parts.push(qsTr("Committed %1").arg(root.ago(root.committedMs)));
        return parts.join(" · ");
    }

    readonly property string freshnessText: UpdateStatus.checkFreshness()

    function ago(ms): string {
        if (!ms || ms <= 0)
            return "";
        return qsTr("%1 ago").arg(UpdateStatus.formatDuration(UpdateStatus.now - ms));
    }

    function open(url): void {
        if (url !== "")
            Qt.openUrlExternally(url);
    }

    function copy(text): void {
        if (text === "")
            return;
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "--", text]);
    }

    implicitHeight: card.implicitHeight

    ConnectedRect {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        first: true
        last: true
        implicitHeight: content.implicitHeight + Tokens.padding.largeIncreased * 2

        ColumnLayout {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.extraSmall

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledRect {
                    implicitWidth: channelLabel.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: channelLabel.implicitHeight + Tokens.padding.extraSmall
                    radius: Tokens.rounding.full
                    color: Qt.alpha(Colours.palette.m3primary, 0.18)

                    StyledText {
                        id: channelLabel

                        anchors.centerIn: parent
                        text: UpdateChecker.currentBranch
                        font: Tokens.font.label.small
                        color: Colours.palette.m3primary
                    }
                }

                StyledText {
                    visible: root.shortLabel !== "" && text !== ""
                    text: root.versionMode ? qsTr("Installed") : qsTr("You're on")
                    font: Tokens.font.label.small
                    color: Colours.palette.m3onSurfaceVariant
                }

                StyledText {
                    visible: root.shortLabel !== ""
                    text: root.shortLabel !== "" && root.versionMode ? "v" + root.shortLabel : root.shortLabel
                    font: Tokens.font.mono.small
                    color: Colours.palette.m3onSurface
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledRect {
                    readonly property string label: root.distanceText

                    implicitWidth: distanceLabel.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: distanceLabel.implicitHeight + Tokens.padding.extraSmall
                    radius: Tokens.rounding.full
                    color: Qt.alpha(root.distanceQuiet ? Colours.palette.m3outline : Colours.palette.m3primary, 0.18)

                    StyledText {
                        id: distanceLabel

                        anchors.centerIn: parent
                        text: parent.label
                        font: Tokens.font.label.small
                        color: root.distanceQuiet ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3primary
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.versionMode ? "" : root.subjectLabel
                font: NexusStyle.secondaryFont
                color: Colours.palette.m3onSurface
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                visible: text !== ""
                text: root.detailText
                font: NexusStyle.secondaryFont
                color: Colours.palette.m3onSurfaceVariant
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.newestText
                font: NexusStyle.secondaryFont
                color: UpdateChecker.hasUpdate ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: root.freshnessText
                    font: Tokens.font.label.small
                    color: UpdateChecker.checkFailed ? Colours.palette.m3error : Colours.palette.m3outline
                    elide: Text.ElideRight
                }

                TextButton {
                    visible: root.shortLabel !== ""
                    text: root.versionMode ? qsTr("Copy version") : qsTr("Copy hash")
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.copy(root.shortLabel)
                }

                TextButton {
                    visible: root.commitUrl !== ""
                    text: qsTr("View commit")
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.open(root.commitUrl)
                }

                TextButton {
                    visible: root.compareUrl !== ""
                    text: root.behind === 1 ? qsTr("Compare 1 commit") : qsTr("Compare %1 commits").arg(root.behind)
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.open(root.compareUrl)
                }
            }
        }
    }
}
