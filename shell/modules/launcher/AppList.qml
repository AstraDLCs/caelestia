pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services
import "services/mergeResults.js" as MergeResults

StyledListView {
    id: root

    required property StyledTextField search
    required property DrawerVisibilities visibilities

    property string displayText

    readonly property string requestedState: stateForText(search.text)
    readonly property string displayState: stateForText(displayText)

    // krunnerResults is an explicit binding dependency: QML does not track property
    // reads inside function bodies, so Search.results must appear directly in a
    // binding expression for the model to re-evaluate when results arrive.
    readonly property var krunnerResults: Search.results

    readonly property string searchQuery: root.searchQueryForText(search.text)

    function syncDisplayText(): void {
        if (!visibilities.launcher || requestedState === displayState)
            displayText = search.text;
    }

    function stateForText(text: string): string {
        const prefix = GlobalConfig.launcher.actionPrefix;
        if (text.startsWith(prefix)) {
            for (const action of ["calc", "scheme", "variant", "emoji", "clipboard", "windows", "search"])
                if (text.startsWith(`${prefix}${action} `))
                    return action;

            return "actions";
        }

        return "apps";
    }

    /// Whether the normal app search should also ask the system for results. The
    /// launcher's own prefixes narrow the app search in ways KRunner does not
    /// understand, so those queries stay local.
    function blendsSystemSearch(text: string): bool {
        return GlobalConfig.launcher.krunnerInSearch && stateForText(text) === "apps" && text.trim().length > 1 && !text.startsWith(GlobalConfig.launcher.specialPrefix);
    }

    function searchQueryForText(text: string): string {
        const prefix = `${GlobalConfig.launcher.actionPrefix}search `;
        if (text.startsWith(prefix))
            return text.slice(prefix.length);

        // The system search follows the normal query when it is blended into the
        // app results; a single letter would otherwise fire a runner query per key.
        return blendsSystemSearch(text) ? text : "";
    }

    // A menu entry a plugin declared for the launcher. Matched on its label and the keywords
    // the plugin gave it, and only offered when the plugin was actually granted menu access:
    // a result that cannot do anything is noise rather than a menu entry to be discovered.
    function pluginResults(text: string): var {
        const query = text.trim().toLowerCase();
        const out = [];
        for (const item of MenuRegistry.launcherItems) {
            if (!item.granted)
                continue;
            const haystack = [item.label].concat(item.keywords).join(" ").toLowerCase();
            if (!haystack.includes(query))
                continue;
            out.push(item);
        }
        return out;
    }

    function resultsForText(text: string): var {
        switch (stateForText(text)) {
        case "search": {
            const q = root.searchQueryForText(text).trim();
            const url = WebSearch.searchUrl(q);
            if (!url || Search.results.some(match => match.runner === "krunner_webshortcuts"))
                return Search.results;

            return Search.results.concat([{
                webSearchUrl: url,
                text: qsTr("Search %1 for \"%2\"").arg(WebSearch.currentName).arg(q),
                icon: "internet-web-browser"
            }]);
        }
        case "actions":
            return Actions.search(text);
        case "calc":
            return [0];
        case "scheme":
            return Schemes.query(text);
        case "variant":
            return M3Variants.query(text);
        case "emoji": {
            const prefix = GlobalConfig.launcher.actionPrefix;
            const q = root.search.text.slice((prefix + "emoji ").length).toLowerCase();
            if (!q)
                return Emojis.getSortedItems();
            return Emojis.search(q);
        }
        case "clipboard": {
            const prefix = GlobalConfig.launcher.actionPrefix;
            const q = root.search.text.slice((prefix + "clipboard ").length).toLowerCase();
            if (!q)
                return Clipboard.getSortedItems();
            return Clipboard.items.filter(function (item) {
                return item.preview.toLowerCase().includes(q);
            });
        }
        case "windows":
            return Windows.items;
        default: {
            const apps = Apps.search(text).concat(root.pluginResults(text));
            if (!blendsSystemSearch(text))
                return apps;

            return MergeResults.mergeResults(apps, root.krunnerResults);
        }
        }
    }

    function openContextMenu(app: DesktopEntry, targetItem: Item): void {
        contextMenu.openFor(app, targetItem);
    }

    model: ScriptModel {
        values: root.resultsForText(root.displayText)
        onValuesChanged: root.currentIndex = 0
    }

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical
    implicitHeight: Math.max(0, (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(Config.launcher.maxShown, count) - spacing)
    cacheBuffer: Tokens.sizes.launcher.itemHeight * 10

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false
    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.m3onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }


    state: visibilities.launcher ? requestedState : displayState

    onSearchQueryChanged: Search.search(root.searchQuery)

    onStateChanged: {
        if (state === "scheme" || state === "variant")
            Schemes.reload();
        if (state === "emoji")
            Emojis.reload();
        if (state === "clipboard")
            Clipboard.reload();

        if (state !== "scheme" && state !== "variant") {
            Colours.clearPreview();
        }
    }

    onCurrentItemChanged: {
        if (state === "scheme" || state === "variant") {
            if (currentItem && currentItem.modelData)
                previewTimer.restart();
        }
    }

    Component.onDestruction: {
        Colours.clearPreview();
    }

    Component.onCompleted: displayText = search.text

    transitions: Transition {
        enabled: root.visibilities.launcher && !root.visibilities.skipLauncherAnim

        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 1
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 1
                    to: 0.9
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
            }
            PropertyAction {
                target: root
                property: "delegate"
                value: null
            }
            ScriptAction {
                script: root.displayText = root.search.text
            }
            PropertyAction {
                target: root
                property: "delegate"
            }
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 0.9
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
            }
            PropertyAction {
                targets: [root.add, root.remove]
                property: "enabled"
                value: true
            }
        }
    }

    add: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 0
            to: 1
        }
    }

    remove: Transition {
        enabled: !root.state

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 1
            to: 0
        }
    }

    move: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    addDisplaced: Transition {
        Anim {
            property: "y"
            type: Anim.StandardSmall
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    displaced: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.delegate: mixedItem
            }
        },
        State {
            name: "actions"

            PropertyChanges {
                root.delegate: actionItem
            }
        },
        State {
            name: "calc"

            PropertyChanges {
                root.delegate: calcItem
            }
        },
        State {
            name: "scheme"

            PropertyChanges {
                root.delegate: schemeItem
            }
        },
        State {
            name: "variant"

            PropertyChanges {
                root.delegate: variantItem
            }
        },
        State {
            name: "emoji"

            PropertyChanges {
                root.delegate: emojiItem
            }
        },
        State {
            name: "clipboard"

            PropertyChanges {
                root.delegate: clipItem
            }
        },
        State {
            name: "windows"

            PropertyChanges {
                root.delegate: windowsItem
            }
        },
        State {
            name: "search"

            PropertyChanges {
                root.delegate: krunnerItem
            }
        }
    ]

    Component {
        id: appItem

        AppItem {
            list: root
            visibilities: root.visibilities
        }
    }

    Component {
        id: mixedItem

        Item {
            id: mixedRow

            required property var modelData

            readonly property bool isKRunner: modelData?.runner !== undefined
            readonly property bool isPlugin: modelData?.pluginId !== undefined
            property Item content: null

            // The app row and the KRunner row both declare their model as a required
            // property, which a Loader cannot supply, so the row is built directly.
            function rebuild(): void {
                if (content) {
                    content.visible = false;
                    content.destroy();
                    content = null;
                }
                content = (isPlugin ? pluginRow : (isKRunner ? krunnerRow : appRow)).createObject(mixedRow, isPlugin || isKRunner ? {
                    modelData: mixedRow.modelData,
                    list: root
                } : {
                    modelData: mixedRow.modelData,
                    list: root,
                    visibilities: root.visibilities
                });
            }

            function activate(): void {
                if (content && typeof content.activate === "function")
                    content.activate();
            }

            anchors.left: parent?.left
            anchors.right: parent?.right
            implicitHeight: content ? content.implicitHeight : 0

            Component.onCompleted: rebuild()

            onModelDataChanged: rebuild()
        }
    }

    Component {
        id: appRow

        AppItem {
            modelData: mixedRow.modelData
            list: root
            visibilities: root.visibilities
        }
    }

    Component {
        id: pluginRow

        PluginMenuRow {
            modelData: mixedRow.modelData
            list: root
        }
    }

    Component {
        id: krunnerRow

        KRunnerItem {
            modelData: mixedRow.modelData
            list: root
        }
    }

    Component {
        id: actionItem

        ActionItem {
            list: root
        }
    }

    Component {
        id: calcItem

        CalcItem {
            list: root
        }
    }

    Component {
        id: schemeItem

        SchemeItem {
            list: root
        }
    }

    Component {
        id: variantItem

        VariantItem {
            list: root
        }
    }

    Component {
        id: emojiItem

        EmojiItem {
            list: root
        }
    }

    Component {
        id: clipItem

        ClipItem {
            list: root
        }
    }

    Component {
        id: windowsItem

        WindowSwitcherItem {
            list: root
        }
    }

    Component {
        id: krunnerItem

        KRunnerItem {
            list: root
        }
    }

    Timer {
        id: previewTimer

        interval: 100
        onTriggered: {
            if (!root.visibilities.launcher) return;
            if (!root.currentItem || !root.currentItem.modelData) return;
            if (root.state === "scheme") {
                const schemeData = root.currentItem.modelData;
                Colours.loadPreview(JSON.stringify({ name: schemeData.name, flavour: schemeData.flavour, variant: Colours.variant, mode: Colours.light ? "light" : "dark", colours: schemeData.colours }));
            } else if (root.state === "variant") {
                const variantData = root.currentItem.modelData;
                M3Variants.previewVariant(variantData.variant);
            }
        }
    }

    AppContextMenu {
        id: contextMenu

        attachTo: root
        visibilities: root.visibilities
    }

    Connections {
        function onTextChanged() {
            root.syncDisplayText();
        }

        target: root.search
    }

    Connections {
        function onLauncherChanged() {
            root.syncDisplayText();
        }

        target: root.visibilities
    }
}
