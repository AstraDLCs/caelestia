pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import Caelestia.Config
import qs.components
import qs.modules.nexus

StackView {
    id: root

    required property NexusState nState
    property var pages: []
    readonly property int animMovement: Tokens.padding.extraExtraLarge * 2
    readonly property var pageMap: ({})
    property int pageIdx: -1

    function buildPageMap(): void {
        for (let i = 0; i < pages.length; i++) {
            const item = pages[i];
            if (!item || !item.key)
                continue;
            pageMap[item.key] = item.component ?? item;
        }
    }

    function openSubPage(target: string, immediate: bool): void {
        const page = pageMap[target];
        if (page) {
            push(page, {
                nState,
                showBackButton: !PageCompRegistry.isRootPage(root.pageIdx, target)
            }, immediate ? StackView.Immediate : StackView.PushTransition);
        } else {
            console.warn(logCat, "Attempted to open invalid sub-page key:", target);
            nState.closeSubPage();
        }
    }

    function switchToPage(target: string): void {
        const page = pageMap[target];
        if (page) {
            root.popToIndex(0, StackView.Immediate);
            root.replace(page, {
                nState,
                showBackButton: !PageCompRegistry.isRootPage(root.pageIdx, target)
            }, StackView.Immediate);
        }
    }

    clip: busy

    Component.onCompleted: {
        if (!pages || pages.length === 0) {
            pages = root.pageIdx >= 0 ? PageCompRegistry.collectAllPagesForCategory(root.pageIdx) : [];
        }
        root.buildPageMap();
        root.openSubPage(nState.rootPageKey, true);
        for (let i = 0; i < nState.openPages.length; i++)
            root.openSubPage(nState.openPages[i], true);
    }

    pushEnter: Transition {
        SequentialAnimation {
            PropertyAction {
                property: "opacity"
                value: 0
            }
            PauseAnimation {
                duration: Tokens.anim.durations.expressiveDefaultEffects
            }
            ParallelAnimation {
                Anim {
                    property: "opacity"
                    to: 1
                    type: Anim.SlowEffects
                }
                Anim {
                    property: "x"
                    from: root.animMovement
                    to: 0
                    type: Anim.SlowEffects
                }
            }
        }
    }

    pushExit: Transition {
        Anim {
            property: "opacity"
            to: 0
            type: Anim.DefaultEffects
        }
    }

    popEnter: Transition {
        SequentialAnimation {
            PropertyAction {
                property: "opacity"
                value: 0
            }
            PauseAnimation {
                duration: Tokens.anim.durations.expressiveDefaultEffects
            }
            ParallelAnimation {
                Anim {
                    property: "opacity"
                    to: 1
                    type: Anim.SlowEffects
                }
                Anim {
                    property: "x"
                    from: -root.animMovement
                    to: 0
                    type: Anim.SlowEffects
                }
            }
        }
    }

    popExit: Transition {
        Anim {
            property: "opacity"
            to: 0
            type: Anim.DefaultEffects
        }
    }

    LoggingCategory {
        id: logCat

        name: "caelestia.nexus"
        defaultLogLevel: LoggingCategory.Info
    }

    Connections {
        function onPageSelected(pageIdx: int, pageKey: string): void {
            if (root.pageIdx >= 0 && root.pageIdx !== pageIdx)
                return;
            root.switchToPage(pageKey);
        }

        function onSubPageOpened(pageKey: string): void {
            root.openSubPage(pageKey, false);
        }

        function onSubPageClosed(): void {
            if (root.depth < root.nState.openPages.length) {
                console.log(logCat, "Attempted to close page while depth < stack depth. Ignoring.");
                return;
            }
            root.pop();
        }

        target: root.nState
    }
}
