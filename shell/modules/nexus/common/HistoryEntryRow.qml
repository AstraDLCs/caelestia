pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common
import "updateModel.js" as UpdateModel

Item {
    id: root

    required property var row

    property bool isOpen: false
    property bool selectable: true
    property double now: Date.now()


    readonly property var entry: root.row.entry
    readonly property bool isNewer: root.row.isNewer === true
    readonly property bool isOlder: root.row.isOlder === true
    readonly property bool isHousekeeping: root.row.isHousekeeping === true
    readonly property bool isPull: root.entry.prNumber !== ""
    readonly property bool isCurrent: root.entry.state === "current"
    readonly property bool isRelease: root.entry.isRelease
    readonly property string typeLabel: root.typeOf(root.entry.type).label
    readonly property color accent: root.typeOf(root.entry.type).color
    readonly property string tagText: root.entry.tags.length > 0 ? root.entry.tags.join(" ") : ""
    readonly property string url: root.isRelease ? root.entry.url : UpdateModel.commitUrl(root.entry.fullHash)
    readonly property string metaText: {
        if (root.isPull)
            return [qsTr("PR #%1").arg(root.entry.prNumber), root.childText(), root.ago(root.entry.dateMs)].filter(part => part !== "").join(" · ");
        const parts = [];
        if (!root.isRelease && root.entry.label !== "")
            parts.push(root.entry.label);
        if (root.entry.dateMs > 0)
            parts.push(root.ago(root.entry.dateMs));
        if (!root.isRelease && root.entry.author !== "")
            parts.push(root.entry.author);
        return parts.join(" · ");
    }
    readonly property string detailText: {
        const parts = [];
        if (root.entry.author !== "" && !root.isRelease)
            parts.push(root.entry.author);
        if (root.entry.dateMs > 0)
            parts.push(new Date(root.entry.dateMs).toLocaleString(Qt.locale(), Locale.ShortFormat));
        const count = root.entry.fileCount > 0 ? root.entry.fileCount : root.entry.files.length;
        if (count > 0)
            parts.push(count === 1 ? qsTr("1 file") : qsTr("%1 files").arg(count));
        return parts.join(" · ");
    }
    readonly property string areaText: root.areaSummary(root.entry.files)
    readonly property string fileText: root.fileList(root.entry.files)
    readonly property var children: root.entry.children
    readonly property bool canInstall: root.selectable && (root.isNewer || root.isRelease)

    property bool hovered: false

    signal toggled
    signal dismissed
    signal installRequested
    signal openUrl(string url)

    function typeOf(type): var {
        const types = {
            feat: {
                label: qsTr("New"),
                color: Colours.palette.m3primary
            },
            fix: {
                label: qsTr("Fixed"),
                color: Colours.palette.m3error
            },
            perf: {
                label: qsTr("Faster"),
                color: Colours.palette.m3secondaryFixedDim
            },
            refactor: {
                label: qsTr("Refactor"),
                color: Colours.palette.m3secondary
            },
            style: {
                label: qsTr("Style"),
                color: Colours.palette.m3tertiaryFixedDim
            },
            docs: {
                label: qsTr("Docs"),
                color: Colours.palette.m3tertiary
            },
            test: {
                label: qsTr("Tests"),
                color: Colours.palette.m3primaryFixedDim
            },
            build: {
                label: qsTr("Build"),
                color: Colours.palette.m3outline
            },
            ci: {
                label: qsTr("CI"),
                color: Colours.palette.m3outline
            },
            chore: {
                label: qsTr("Chore"),
                color: Colours.palette.m3outline
            },
            revert: {
                label: qsTr("Reverted"),
                color: Colours.palette.m3error
            }
        };
        return types[type] || {
            label: "",
            color: Colours.palette.m3outlineVariant
        };
    }

    function ago(ms): string {
        if (!ms || ms <= 0)
            return "";
        return qsTr("%1 ago").arg(UpdateStatus.formatDuration(root.now - ms));
    }

    function areaSummary(files): string {
        const areas = UpdateModel.areasForPaths(files);
        const parts = [];
        for (let i = 0; i < areas.length && i < 3; i++)
            parts.push(areas[i].count > 1 ? qsTr("%1 %2").arg(areas[i].area).arg(areas[i].count) : areas[i].area);
        return parts.join(" · ");
    }

    function fileList(files): string {
        const names = [];
        for (let i = 0; i < files.length && i < 6; i++)
            names.push(files[i].split("/").pop());
        const text = names.join(", ");
        return files.length > names.length ? qsTr("%1, and %2 more").arg(text).arg(files.length - names.length) : text;
    }

    function childText(): string {
        if (root.entry.childCount === 0)
            return "";
        return root.entry.childCount === 1 ? qsTr("1 commit") : qsTr("%1 commits").arg(root.entry.childCount);
    }

    implicitHeight: Math.max(56, rowBody.implicitHeight + 16)
    activeFocusOnTab: root.selectable

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            root.dismissed();
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.toggled();
            event.accepted = true;
        }
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: root.isPull ? qsTr("Pull request %1: %2").arg(root.entry.prNumber).arg(root.entry.title) : (root.isNewer ? qsTr("Newer: %1").arg(root.entry.title) : qsTr("Older: %1").arg(root.entry.title))
    Accessible.description: root.metaText
    Accessible.checkable: root.selectable
    Accessible.checked: root.isOpen

    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.extraSmall
        color: Colours.palette.m3onSurface
        opacity: root.hovered ? 0.07 : 0.0

        Behavior on opacity {
            Anim {
                type: Anim.FastEffects
            }
        }
    }

    Rectangle {
        x: 5
        y: 0
        width: 2
        height: root.height
        color: Colours.palette.m3outlineVariant
        opacity: 0.5
    }

    Rectangle {
        id: dot

        readonly property real diameter: root.isOpen ? 14 : 10

        x: 6 - diameter / 2
        y: 24 - diameter / 2
        width: diameter
        height: diameter
        radius: diameter / 2
        color: root.isCurrent || root.isOpen ? Colours.palette.m3primary : (root.isNewer ? "transparent" : Colours.palette.m3outlineVariant)
        border.color: root.isNewer && !root.isCurrent && !root.isOpen ? root.accent : "transparent"
        border.width: root.isNewer && !root.isCurrent && !root.isOpen ? 2 : 0

        Behavior on color {
            CAnim {}
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.selectable
        hoverEnabled: true
        cursorShape: root.selectable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onEntered: root.hovered = true
        onExited: root.hovered = false
        onClicked: root.toggled()
    }

    Column {
        id: rowBody

        anchors {
            left: parent.left
            leftMargin: Tokens.padding.largeIncreased
            right: parent.right
            rightMargin: Tokens.padding.small
            top: parent.top
            topMargin: 8
        }
        spacing: 2

        RowLayout {
            width: parent.width
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                visible: root.isPull
                fontStyle: Tokens.font.icon.small
                text: "merge"
                color: root.isOpen || root.isNewer ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                Layout.fillWidth: true
                text: root.entry.title
                font: root.isCurrent || root.isOpen ? Tokens.font.body.medium : Tokens.font.body.small
                color: root.isCurrent || root.isOpen ? Colours.palette.m3primary : (root.isNewer ? Colours.palette.m3onSurface : (root.isHousekeeping ? Colours.palette.m3outline : Colours.palette.m3onSurfaceVariant))
                elide: Text.ElideRight

                Behavior on color {
                    CAnim {}
                }
            }

            StyledRect {
                visible: root.tagText !== ""
                Layout.alignment: Qt.AlignVCenter
                color: Qt.alpha(Colours.palette.m3tertiary, 0.22)
                radius: Tokens.rounding.full
                implicitWidth: tagLabel.implicitWidth + Tokens.padding.small * 2
                implicitHeight: tagLabel.implicitHeight + Tokens.padding.extraSmall

                StyledText {
                    id: tagLabel

                    anchors.centerIn: parent
                    text: root.tagText
                    font: NexusStyle.secondaryFont
                    color: Colours.palette.m3tertiary
                }
            }

            StyledRect {
                visible: root.typeLabel !== ""
                Layout.alignment: Qt.AlignVCenter
                color: Qt.alpha(root.accent, 0.22)
                radius: Tokens.rounding.full
                implicitWidth: chip.implicitWidth + Tokens.padding.small * 2
                implicitHeight: chip.implicitHeight + Tokens.padding.extraSmall

                StyledText {
                    id: chip

                    anchors.centerIn: parent
                    text: root.typeLabel
                    font: NexusStyle.secondaryFont
                    color: root.accent
                }
            }
        }

        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.metaText
            font: NexusStyle.secondaryFont
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }

        StyledText {
            width: parent.width
            visible: root.isOpen && text !== ""
            text: root.isOpen ? root.detailText : ""
            font: NexusStyle.secondaryFont
            color: Colours.palette.m3onSurface
            elide: Text.ElideRight
        }

        Column {
            width: parent.width
            visible: root.isOpen && root.children.length > 0
            spacing: 1

            Repeater {
                model: root.isOpen ? root.children.slice(0, 5) : []

                delegate: StyledText {
                    required property var modelData

                    width: rowBody.width
                    text: "· " + modelData.subject
                    font: NexusStyle.secondaryFont
                    color: Colours.palette.m3onSurfaceVariant
                    elide: Text.ElideRight
                }
            }

            StyledText {
                width: parent.width
                visible: root.isOpen && root.children.length > 5
                text: qsTr("and %1 more").arg(root.children.length - 5)
                font: NexusStyle.secondaryFont
                color: Colours.palette.m3outline
            }
        }

        StyledText {
            width: parent.width
            visible: root.isOpen && root.areaText !== ""
            text: root.isOpen ? root.areaText : ""
            font: NexusStyle.secondaryFont
            color: Colours.palette.m3onSurfaceVariant
            elide: Text.ElideRight
        }

        StyledText {
            width: parent.width
            visible: root.isOpen && root.fileText !== ""
            text: root.isOpen ? root.fileText : ""
            font: Tokens.font.label.small
            color: Colours.palette.m3outline
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        RowLayout {
            width: parent.width
            visible: root.isOpen
            spacing: Tokens.spacing.small

            TextButton {
                visible: root.canInstall
                text: root.isRelease ? qsTr("Install %1").arg(root.entry.label) : qsTr("Install this commit")
                type: TextButton.Tonal
                font: Tokens.font.label.medium
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.extraSmall
                onClicked: root.installRequested()
            }

            TextButton {
                visible: root.url !== ""
                text: root.isPull ? qsTr("View PR") : (root.isRelease ? qsTr("Release page") : qsTr("View on GitHub"))
                type: TextButton.Text
                font: Tokens.font.label.medium
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.extraSmall
                onClicked: root.openUrl(root.url)
            }

            TextButton {
                visible: root.isPull && root.entry.fullHash !== ""
                text: qsTr("View merge commit")
                type: TextButton.Text
                font: Tokens.font.label.medium
                horizontalPadding: Tokens.padding.medium
                verticalPadding: Tokens.padding.extraSmall
                onClicked: root.openUrl(UpdateModel.commitUrl(root.entry.fullHash))
            }

            Item {
                Layout.fillWidth: true
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Tokens.rounding.extraSmall
        color: "transparent"
        border.width: 2
        border.color: Colours.palette.m3primary
        visible: root.activeFocus
    }
}
