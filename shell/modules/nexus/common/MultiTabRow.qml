pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

ConnectedRect {
    id: root

    property string icon: ""
    property string label: ""
    property string subtext: ""
    property var tabs: []
    property string activeTab: tabs.length > 0 ? tabs[0].id : ""
    property bool paired: false
    property bool showReset: false
    property bool showTabs: true
    property var resetProperties: []
    property string resetTooltip: root.paired ? qsTr("Reset all settings") : qsTr("Reset %1 settings").arg(root.activeTabLabel)

    readonly property var activeTabObj: {
        for (const t of root.tabs) {
            if (t.id === root.activeTab)
                return t;
        }
        return root.tabs[0] ?? ({});
    }
    readonly property string activeTabLabel: root.activeTabObj?.label ?? ""
    readonly property var activeConfig: root.activeTabObj?.config ?? null
    readonly property var activeGlobalConfig: root.activeTabObj?.globalConfig ?? null
    readonly property bool isDirty: {
        if (!root.showReset || !root.resetProperties || root.resetProperties.length === 0)
            return false;
        for (const p of root.resetProperties) {
            if (root.paired) {
                for (const t of root.tabs) {
                    if (root._entryDirty(p, t))
                        return true;
                }
            } else if (root._entryDirty(p, root.activeTabObj)) {
                return true;
            }
        }
        return false;
    }

    readonly property bool isNavContainer: true

    default property alias content: bodyLayout.data
    property alias headerActions: headerActionsLayout.data

    signal resetRequested(string targetTab)

    function isActionFocused(item: var): bool {
        if (!headerNav.isSelected || !item)
            return false;
        const targets = headerNav._targets();
        const idx = targets.findIndex(t => t.type === "action" && t.item === item);
        return idx >= 0 && headerNav.subIndex === idx;
    }

    function _propName(propOrMap: var, tabId: string): string {
        if (typeof propOrMap === "string")
            return propOrMap;
        if (propOrMap?.tab !== undefined)
            return propOrMap.tab === tabId ? (propOrMap.prop ?? "") : "";
        return propOrMap?.[tabId] ?? "";
    }

    function _entryDirty(entry: var, tabObj: var): bool {
        if (!tabObj)
            return false;
        const name = root._propName(entry, tabObj.id);
        if (!name)
            return false;
        const node = (typeof entry === "object" && entry?.node) ? entry.node : tabObj.config;
        return root._propDirty(node, name);
    }

    function _resetEntry(entry: var, tabObj: var): void {
        if (!tabObj)
            return;
        const name = root._propName(entry, tabObj.id);
        if (!name)
            return;
        const globalNode = (typeof entry === "object" && entry?.globalNode) ? entry.globalNode : tabObj.globalConfig;
        if (globalNode)
            globalNode.resetOption(name);
    }

    function _propDirty(node: var, prop: string): bool {
        if (!node || !prop)
            return false;
        const cur = node[prop];
        const def = node.descriptorFor(prop).defaultValue;
        if (typeof cur === "number" && typeof def === "number")
            return Math.abs(cur - def) > 0.005;
        return cur !== def;
    }

    function resetFor(propOrMap: var): var {
        if (root.paired) {
            return {
                customGet: () => {
                    for (const t of root.tabs) {
                        if (root._propDirty(t.globalConfig, root._propName(propOrMap, t.id)))
                            return true;
                    }
                    return false;
                },
                customDef: false,
                customSet: () => {
                    for (const t of root.tabs) {
                        const name = root._propName(propOrMap, t.id);
                        if (t.globalConfig && name)
                            t.globalConfig.resetOption(name);
                    }
                }
            };
        }
        return {
            node: root.activeGlobalConfig,
            setting: root._propName(propOrMap, root.activeTab)
        };
    }

    function resetProps(props: var): void {
        if (root.paired) {
            for (const t of root.tabs) {
                for (const p of props)
                    root._resetEntry(p, t);
            }
            return;
        }
        for (const p of props)
            root._resetEntry(p, root.activeTabObj);
    }

    function setSetting(propOrMap: var, value: var): void {
        if (root.paired) {
            for (const t of root.tabs) {
                const name = root._propName(propOrMap, t.id);
                if (t.globalConfig && name)
                    t.globalConfig[name] = value;
            }
            return;
        }
        const name = root._propName(propOrMap, root.activeTab);
        if (root.activeGlobalConfig && name)
            root.activeGlobalConfig[name] = value;
    }

    Layout.fillWidth: true
    implicitHeight: mainLayout.implicitHeight + Tokens.padding.large * 2

    ColumnLayout {
        id: mainLayout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        StyledRect {
            id: headerNav

            readonly property bool navigable: (root.showTabs && root.tabs.length > 1 && !root.paired) || headerActionsLayout.visible || (root.showReset && root.isDirty)
            property bool isSelected: false
            property int subIndex: 0

            function _targets(): var {
                const list = [];
                if (root.showTabs && root.tabs.length > 1 && !root.paired) {
                    for (let i = 0; i < root.tabs.length; i++)
                        list.push({ type: "tab", index: i });
                }
                for (let i = 0; i < headerActionsLayout.children.length; i++) {
                    const child = headerActionsLayout.children[i];
                    if (child.visible && child.enabled !== false)
                        list.push({ type: "action", item: child });
                }
                if (root.showReset && root.isDirty)
                    list.push({ type: "reset" });
                return list;
            }

            function stepLeft(): bool {
                const targets = _targets();
                if (targets.length === 0)
                    return false;
                subIndex = (subIndex - 1 + targets.length) % targets.length;
                return true;
            }

            function stepRight(): bool {
                const targets = _targets();
                if (targets.length === 0)
                    return false;
                subIndex = (subIndex + 1) % targets.length;
                return true;
            }

            function activate(): void {
                const targets = _targets();
                if (targets.length === 0)
                    return;
                const idx = Math.max(0, Math.min(subIndex, targets.length - 1));
                const t = targets[idx];
                if (t.type === "tab")
                    root.activeTab = root.tabs[t.index].id;
                else if (t.type === "action" && typeof t.item?.clicked === "function")
                    t.item.clicked();
                else if (t.type === "reset")
                    resetBtn.clicked();
            }

            onIsSelectedChanged: {
                if (!isSelected)
                    return;
                const targets = _targets();
                const tabIdx = targets.findIndex(t => t.type === "tab" && root.tabs[t.index]?.id === root.activeTab);
                subIndex = tabIdx >= 0 ? tabIdx : 0;
            }

            Layout.fillWidth: true
            implicitHeight: headerRow.implicitHeight + Tokens.padding.extraSmall * 2
            radius: Tokens.rounding.medium
            color: headerNav.isSelected ? Colours.layer(Colours.palette.m3surfaceContainerHigh, 2) : "transparent"

            RowLayout {
                id: headerRow

                anchors.fill: parent
                anchors.margins: Tokens.padding.extraSmall
                spacing: Tokens.spacing.medium

                MaterialIcon {
                    visible: root.icon.length > 0
                    text: root.icon
                    color: Colours.palette.m3primary
                    fontStyle: Tokens.font.icon.large
                    Layout.alignment: Qt.AlignVCenter
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: root.label
                        font: Tokens.font.body.large
                        color: Colours.palette.m3onSurface
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        visible: root.subtext.length > 0
                        text: root.subtext
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                        wrapMode: Text.WordWrap
                    }
                }

                StyledRect {
                    id: scopeSwitcher

                    visible: root.showTabs && root.tabs.length > 1
                    enabled: !root.paired
                    opacity: enabled ? 1.0 : 0.45
                    color: Colours.palette.m3surfaceContainerHigh
                    radius: Tokens.rounding.full
                    implicitWidth: scopeRow.implicitWidth + Tokens.padding.extraSmall * 2
                    implicitHeight: scopeRow.implicitHeight + Tokens.padding.extraSmall * 2
                    Layout.alignment: Qt.AlignVCenter

                    RowLayout {
                        id: scopeRow

                        anchors.centerIn: parent
                        spacing: 2

                        Repeater {
                            model: root.tabs.length

                            ScopeTab {
                                required property int index

                                readonly property var tabData: root.tabs[index] ?? ({})
                                readonly property bool focused: headerNav.isSelected && !root.paired && headerNav.subIndex === index

                                label: tabData.label ?? ""
                                icon: tabData.icon ?? ""
                                selected: root.activeTab === tabData.id
                                border.width: focused ? 2 : 0
                                border.color: Colours.palette.m3primary
                                onClicked: root.activeTab = tabData.id
                            }
                        }
                    }
                }

                RowLayout {
                    id: headerActionsLayout

                    visible: children.length > 0
                    spacing: Tokens.spacing.extraSmall
                    Layout.alignment: Qt.AlignVCenter
                }

                IconButton {
                    id: resetBtn

                    readonly property int _targetIndex: {
                        const targets = headerNav._targets();
                        return targets.findIndex(t => t.type === "reset");
                    }
                    readonly property bool isNavFocused: headerNav.isSelected && _targetIndex >= 0 && headerNav.subIndex === _targetIndex

                    visible: root.showReset
                    opacity: root.isDirty ? 1 : 0
                    disabled: !root.isDirty
                    activeFocusOnTab: root.isDirty
                    type: isNavFocused ? IconButton.Tonal : IconButton.Text
                    icon: "restore"
                    font: Tokens.font.icon.medium
                    padding: Tokens.padding.extraSmall
                    onClicked: {
                        if (root.resetProperties && root.resetProperties.length > 0)
                            root.resetProps(root.resetProperties);
                        root.resetRequested(root.activeTab);
                    }
                    Layout.alignment: Qt.AlignVCenter

                    Tooltip {
                        target: resetBtn
                        text: root.resetTooltip
                    }
                }
            }
        }

        StyledRect {
            Layout.fillWidth: true
            color: Colours.palette.m3surfaceContainerLow
            radius: Tokens.rounding.large
            implicitHeight: bodyLayout.implicitHeight + Tokens.padding.small * 2

            ColumnLayout {
                id: bodyLayout

                anchors.fill: parent
                anchors.margins: Tokens.padding.small
                spacing: Tokens.spacing.extraSmall
            }
        }
    }

    component ScopeTab: StyledRect {
        id: tab

        required property string label
        required property string icon
        required property bool selected

        signal clicked

        implicitWidth: tabInner.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: tabInner.implicitHeight + Tokens.padding.small * 2
        radius: Tokens.rounding.full
        color: tab.selected ? Colours.palette.m3secondaryContainer : "transparent"

        StateLayer {
            radius: tab.radius
            color: tab.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
            onClicked: tab.clicked()
        }

        RowLayout {
            id: tabInner

            anchors.centerIn: parent
            spacing: Tokens.spacing.extraSmall

            MaterialIcon {
                visible: tab.icon.length > 0
                text: tab.icon
                fill: tab.selected ? 1 : 0
                fontStyle: Tokens.font.icon.small
                color: tab.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
            }

            StyledText {
                text: tab.label
                font: Tokens.font.label.medium
                color: tab.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
            }
        }

        Behavior on color {
            CAnim {}
        }
    }
}
