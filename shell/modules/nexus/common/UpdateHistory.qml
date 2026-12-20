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

    required property var entries
    property int limit: 5
    property int behindCount: 0
    property string channel: ""
    property string installedShort: ""
    property bool offBranch: false
    property bool expanded: false
    property bool showHousekeeping: false
    property string expandedId: ""
    property bool selectable: true

    readonly property var info: UpdateModel.historyRows(root.entries, {
        limit: root.limit,
        expanded: root.expanded,
        showHousekeeping: root.showHousekeeping,
        offBranch: root.offBranch,
        installed: root.installedShort === "" ? null : {
            id: root.installedShort,
            label: root.installedShort
        }
    })
    readonly property var rows: root.info.rows
    readonly property bool versionMode: !root.info.isCommitList

    readonly property string title: root.versionMode ? qsTr("Release history") : qsTr("What changed")
    readonly property string subtitle: {
        if (root.offBranch)
            return qsTr("Recent commits on %1").arg(root.channel);
        if (!root.versionMode && root.behindCount > 0 && UpdateChecker.sinceTag !== "" && UpdateChecker.sinceCount > 0)
            return qsTr("%1 commits since %2").arg(UpdateChecker.sinceCount).arg(UpdateChecker.sinceTag);
        if (root.behindCount > 0)
            return root.versionMode ? (root.behindCount === 1 ? qsTr("1 release since yours") : qsTr("%1 releases since yours").arg(root.behindCount)) : (root.behindCount === 1 ? qsTr("1 commit on %1 since your build").arg(root.channel) : qsTr("%1 commits on %2 since your build").arg(root.behindCount).arg(root.channel));
        return root.versionMode ? qsTr("No release newer than yours") : qsTr("Your build is the newest on %1").arg(root.channel);
    }

    readonly property string digestSentence: {
        if (root.versionMode || root.offBranch || root.behindCount <= 0)
            return "";
        const counts = UpdateChecker.rangeCounts;
        const parts = [];
        if (counts.total > 0)
            parts.push(counts.total === 1 ? qsTr("1 change since your build") : qsTr("%1 changes since your build").arg(counts.total));
        const kinds = [];
        if (counts.features > 0)
            kinds.push(qsTr("%1 new").arg(counts.features));
        if (counts.fixes > 0)
            kinds.push(qsTr("%1 fixed").arg(counts.fixes));
        const other = counts.other;
        if (other > 0)
            kinds.push(qsTr("%1 other").arg(other));
        if (kinds.length > 0)
            parts.push(kinds.join(", "));
        return parts.join(" · ");
    }

    readonly property string primaryControl: {
        if (root.loading)
            return qsTr("Loading…");
        if (root.offBranch) {
            if (!root.expanded)
                return root.info.recentCount === 0 ? "" : (root.info.recentCount === 1 ? qsTr("Show the commit") : qsTr("Show all %1").arg(root.info.recentCount));
            return root.info.recentCount > root.limit ? qsTr("Show newest %1").arg(root.limit) : "";
        }
        if (!root.expanded) {
            if (root.wantedCount > 0) {
                if (root.wantedCount > root.loadCap)
                    return qsTr("Show newest %1").arg(root.loadCap);
                return root.wantedCount === 1 ? qsTr("Show the newer commit") : qsTr("Show all %1").arg(root.wantedCount);
            }
            if (root.info.hiddenOlder > 0)
                return qsTr("Show %1 older").arg(root.info.hiddenOlder);
            return "";
        }
        if (root.info.newerCount > root.limit)
            return qsTr("Show newest %1").arg(root.limit);
        return "";
    }

    readonly property string housekeepingControl: root.showHousekeeping ? qsTr("Hide housekeeping") : qsTr("Show housekeeping (%1)").arg(root.info.housekeepingCount)
    readonly property int wantedCount: Math.max(root.behindCount, root.info.newerCount)
    readonly property int loadCap: 50
    readonly property bool loading: UpdateChecker.loadingMoreCommits

    signal installRequested(string entryId)
    signal openUrl(string url)
    signal expandRequested(bool value)
    signal housekeepingRequested(bool value)




    function dayText(ms): string {
        if (!ms || ms <= 0)
            return "";
        const today = new Date();
        today.setHours(0, 0, 0, 0);
        const days = Math.round((today.getTime() - ms) / 86400000);
        if (days === 0)
            return qsTr("Today");
        if (days === 1)
            return qsTr("Yesterday");
        return new Date(ms).toLocaleDateString(Qt.locale(), Locale.ShortFormat);
    }




    function toggleControl(): void {
        if (root.loading)
            return;
        root.expandRequested(!root.expanded);
    }

    function toggleRow(entryId): void {
        if (entryId === "")
            return;
        root.expandedId = root.expandedId === entryId ? "" : entryId;
    }

    function open(url): void {
        if (url !== "")
            Qt.openUrlExternally(url);
    }

    function copyDigest(): void {
        const text = UpdateModel.copyDigest(root.digestSentence, root.rows);
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" | wl-copy", "--", text]);
    }

    implicitHeight: visible ? card.implicitHeight : 0
    visible: root.entries.length > 0 || root.behindCount > 0

    ConnectedRect {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        first: true
        last: true
        implicitHeight: content.implicitHeight + Tokens.padding.medium * 2

        ColumnLayout {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Tokens.padding.largeIncreased
            spacing: Tokens.spacing.small

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: root.title
                        font: Tokens.font.label.medium
                        color: Colours.palette.m3onSurface
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.subtitle
                        font: NexusStyle.secondaryFont
                        color: Colours.palette.m3onSurfaceVariant
                        elide: Text.ElideRight
                    }
                }

                TextButton {
                    visible: root.primaryControl !== ""
                    text: root.primaryControl
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.toggleControl()
                }

                TextButton {
                    visible: root.info.housekeepingCount > 0
                    text: root.housekeepingControl
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.housekeepingRequested(!root.showHousekeeping)
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: root.digestSentence
                    font: NexusStyle.secondaryFont
                    color: Colours.palette.m3onSurfaceVariant
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                TextButton {
                    visible: root.digestSentence !== ""
                    text: qsTr("Copy digest")
                    type: TextButton.Text
                    font: NexusStyle.secondaryFont
                    horizontalPadding: Tokens.padding.medium
                    verticalPadding: Tokens.padding.extraSmall
                    onClicked: root.copyDigest()
                }
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.rows.length === 0 && root.info.recentCount === 0 && root.info.newerCount === 0 && root.info.olderCount === 0
                text: root.versionMode ? qsTr("No releases recorded yet.") : qsTr("No commits recorded yet.")
                font: NexusStyle.secondaryFont
                color: Colours.palette.m3onSurfaceVariant
                wrapMode: Text.Wrap
            }

            Column {
                id: list

                Layout.fillWidth: true
                Layout.topMargin: Tokens.spacing.extraSmall

                Repeater {
                    model: root.rows

                    delegate: Loader {
                        id: rowLoader

                        required property int index
                        required property var modelData

                        readonly property bool isDay: rowLoader.modelData.kind === "day"
                        readonly property bool isEntry: rowLoader.modelData.kind === "entry" || rowLoader.modelData.kind === "pull"

                        width: list.width
                        height: rowLoader.item === null ? 0 : rowLoader.item.implicitHeight
                        sourceComponent: rowLoader.isDay ? dayHeader : (rowLoader.isEntry ? entryRow : divider)

                        Binding {
                            target: rowLoader.item
                            property: "text"
                            value: root.dayText(rowLoader.modelData.dayMs)
                            when: rowLoader.isDay
                        }

                        Binding {
                            target: rowLoader.item
                            property: "label"
                            value: rowLoader.modelData.label === undefined ? "" : rowLoader.modelData.label
                            when: !rowLoader.isDay && !rowLoader.isEntry
                        }

                        Binding {
                            target: rowLoader.item
                            property: "row"
                            value: rowLoader.modelData
                            when: rowLoader.isEntry
                        }

                        Binding {
                            target: rowLoader.item
                            property: "isOpen"
                            value: rowLoader.isEntry ? root.expandedId === rowLoader.modelData.entry.id : false
                            when: rowLoader.isEntry
                        }

                        Binding {
                            target: rowLoader.item
                            property: "selectable"
                            value: root.selectable
                            when: rowLoader.isEntry
                        }

                        Binding {
                            target: rowLoader.item
                            property: "now"
                            value: UpdateStatus.now
                            when: rowLoader.isEntry
                        }
                    }
                }

                Component {
                    id: dayHeader

                    HistoryDayHeader {}
                }

                Component {
                    id: divider

                    HistoryDivider {}
                }

                Component {
                    id: entryRow

                    HistoryEntryRow {
                        onToggled: root.expandedId = root.expandedId === entry.id ? "" : entry.id
                        onDismissed: root.expandedId = ""
                        onInstallRequested: root.installRequested(entry.id)
                        onOpenUrl: url => root.open(url)
                    }
                }
            }
        }
    }
}