import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.bar as Bar
import qs.modules.dashboard as Dashboard
import qs.modules.launcher as Launcher
import qs.modules.notifications as Notifications
import qs.modules.osd as Osd
import qs.modules.overview as Overview
import qs.modules.session as Session
import qs.modules.sidebar as Sidebar
import qs.modules.utilities as Utilities
import qs.modules.bar.popouts as BarPopouts
import qs.modules.osd.floating as FloatingOsd
import qs.modules.utilities.toasts as Toasts
import "../utilities/toasts/corner.js" as Corner

Item {
    id: root

    required property ShellScreen screen
    Config.screen: screen.name
    required property ScreenState screenState
    required property DrawerVisibilities visibilities
    required property Bar.BarWrapper bar
    required property var dockPanel
    required property real borderThickness
    required property real overviewBorderThickness
    property var overviewAnimConfig
    readonly property alias osd: osd
    readonly property alias osdWrapper: osdWrapper
    readonly property alias floatingOsd: floatingOsd
    readonly property alias notifications: notifications
    readonly property alias session: session
    readonly property alias sessionWrapper: sessionWrapper
    readonly property alias launcher: launcher
    readonly property alias launcherAvatar: launcherAvatar
    readonly property alias dashboard: dashboard
    readonly property alias popouts: popoutsWrapper.content
    readonly property alias popoutsWrapper: popoutsWrapper
    readonly property alias utilities: utilities
    readonly property alias toasts: toasts
    readonly property alias sidebar: sidebar
    readonly property alias overview: overview
    readonly property bool osdActive: (GlobalConfig.osd.showInFullscreen || !Kwin.hasFullscreenOn(root.screen?.name ?? "")) && (osd.active || floatingOsd.active)
    readonly property real leftMargin: anchors.leftMargin
    readonly property real rightMargin: anchors.rightMargin
    readonly property real topMargin: anchors.topMargin
    readonly property real bottomMargin: anchors.bottomMargin
    property point cursorPos
    readonly property string notifAutoPosition: {
        const barPos = bar.position;
        const v = barPos === "bottom" ? "bottom" : "top";
        const h = barPos === "right" ? "left" : "right";
        return `${v}-${h}`;
    }
    readonly property string notifPosition: GlobalConfig.notifs.position !== "auto" ? GlobalConfig.notifs.position : notifAutoPosition
    readonly property bool notifAtTop: notifPosition.startsWith("top")
    readonly property bool notifAtBottom: notifPosition.startsWith("bottom")
    readonly property real notifReservedHeight: notifications.implicitHeight > 0 ? notifications.implicitHeight + Tokens.spacing.extraLarge : 0

    /// How tall the notification stack may grow before it would run into a panel that is
    /// open beside it. Measured here because this is the only place that holds every
    /// panel in one coordinate space; the stack gets a number instead of guessing at each
    /// panel in turn.
    readonly property real notifRoom: {
        const bottom = root.height;
        let lowestPanelEdge = 0;
        if (osd.offsetScale < 1)
            lowestPanelEdge = Math.max(lowestPanelEdge, osdWrapper.y + osdWrapper.height);
        if (session.offsetScale < 1)
            lowestPanelEdge = Math.max(lowestPanelEdge, sessionWrapper.y + sessionWrapper.height);
        if (utilities.offsetScale < 1)
            lowestPanelEdge = Math.max(lowestPanelEdge, utilities.y + utilities.height);

        return Math.max(0, bottom - lowestPanelEdge);
    }

    readonly property real sideColumnWidth: Math.max(sidebar.visible ? sidebar.width * (1 - sidebar.offsetScale) : 0, utilities.visible ? utilities.width * (1 - utilities.offsetScale) : 0)
    readonly property bool sideColumnOnLeft: sidebar.hAnchor === "left"

    readonly property bool launcherDetached: visibilities.launcher && Visibilities.launcherMode === "windows" && (Config.tabSwitch.layout !== TabSwitchLayout.Caelestia || Config.tabSwitch.centered)
    readonly property bool launcherAtOsLogo: Config.launcher.openAtOsLogo && !root.launcherDetached && root.bar.osIconItem !== null
    property point osLogoPos: Qt.point(0, 0)

    /// Whether this window has to take the keyboard: a panel that owns text fields is
    /// open. The OSD is deliberately absent, because it only ever shows things, and so is
    /// the notification stack. Panels say it here, where they are built, so the next panel
    /// to grow a text field cannot be forgotten in another file.
    // KWin needs a fresh keyboard request if the launcher reopens mid-fade.
    readonly property bool wantsKeyboard: (Config.launcher.enabled && visibilities.launcher) || session.offsetScale < 1 || dashboard.offsetScale < 1 || sidebar.offsetScale < 1 || overview.visible || utilities.offsetScale < 1 || (popouts.hasCurrent && !popouts.isDockPopout)

    readonly property bool popoutCoversNotifications: {
        if (!popoutsWrapper.visible || popoutsWrapper.offsetScale >= 1 || popoutsWrapper.content.isDockPopout)
            return false;
        const notifW = notifications.implicitWidth > 0 ? notifications.implicitWidth : Tokens.sizes.notifs.width;
        const notifH = notifications.implicitHeight;
        if (notifH <= 0)
            return false;
        const content = popoutsWrapper.content;
        const popW = content.nonAnimWidth;
        const popH = content.nonAnimHeight;
        const popX = popoutsWrapper.targetX;
        let popY = popoutsWrapper.y;
        if (popoutsWrapper.isHorizontal && !content.isDetached)
            popY = popoutsWrapper.activePanel.position === "bottom" ? root.height - popH : 0;
        return popX < notifications.x + notifW && popX + popW > notifications.x
            && popY < notifications.y + notifH && popY + popH > notifications.y;
    }

    readonly property rect notifCornerRect: {
        const w = notifications.implicitWidth > 0 ? notifications.implicitWidth : Tokens.sizes.notifs.width;
        const h = notifications.implicitHeight;
        return Qt.rect(root.notifPosition.endsWith("left") ? 0 : root.width - w, root.notifAtTop ? 0 : root.height - h, w, h);
    }

    readonly property real notifPopoutInset: {
        if (!popoutsWrapper.visible || popoutsWrapper.offsetScale >= 1 || popoutsWrapper.content.isDockPopout)
            return 0;
        const content = popoutsWrapper.content;
        const popW = content.nonAnimWidth;
        const popH = content.nonAnimHeight;
        const popX = popoutsWrapper.targetX;
        const popY = (popoutsWrapper.isHorizontal && !content.isDetached) ? (popoutsWrapper.activePanel.position === "bottom" ? root.height - popH : 0) : popoutsWrapper.y;
        const corner = root.notifCornerRect;
        const sharesCorner = popX < corner.x + corner.width && popX + popW > corner.x
            && popY < corner.y + corner.height && popY + popH > corner.y;
        return sharesCorner ? popH + Tokens.spacing.medium : 0;
    }

    readonly property bool popoutIntersectsSidebar: {
        if (!popoutsWrapper.visible || popoutsWrapper.offsetScale >= 1) return false;
        if (!sidebar.visible) return false;
        if (bar.isHorizontal) {
            const sideLeft = sidebar.x;
            const sideRight = sideLeft + sidebar.width;
            const popLeft = popoutsWrapper.x;
            const popRight = popoutsWrapper.x + popoutsWrapper.content.nonAnimWidth;
            return popLeft < sideRight && popRight > sideLeft;
        } else {
            const sideTop = sidebar.y;
            const sideBottom = sideTop + sidebar.height;
            const popTop = popoutsWrapper.y;
            const popBottom = popoutsWrapper.y + popoutsWrapper.content.nonAnimHeight;
            return popTop < sideBottom && popBottom > sideTop;
        }
    }

    readonly property real defaultBorder: (bar.isIsland || (dockPanel && dockPanel.isIsland)) ? 0 : borderThickness
    readonly property real barLeftOffset: bar.position === "left" ? (bar.visible ? bar.implicitWidth + (bar.isIsland ? bar.islandMargin : 0) : defaultBorder) : defaultBorder
    readonly property real dockLeftOffset: (dockPanel && dockPanel.position === "left" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0
    readonly property real barRightOffset: bar.position === "right" ? (bar.visible ? bar.implicitWidth + (bar.isIsland ? bar.islandMargin : 0) : defaultBorder) : defaultBorder
    readonly property real dockRightOffset: (dockPanel && dockPanel.position === "right" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0
    readonly property real barTopOffset: bar.position === "top" ? (bar.visible ? bar.implicitHeight + (bar.isIsland ? bar.islandMargin : 0) : defaultBorder) : defaultBorder
    readonly property real dockTopOffset: (dockPanel && dockPanel.position === "top" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0
    readonly property real barBottomOffset: bar.position === "bottom" ? (bar.visible ? bar.implicitHeight + (bar.isIsland ? bar.islandMargin : 0) : defaultBorder) : defaultBorder
    readonly property real dockBottomOffset: (dockPanel && dockPanel.position === "bottom" && !dockPanel.disabled && (dockPanel.visible || dockPanel.shouldBeVisible)) ? dockPanel.visualThickness : 0

    function windowCentredX(itemWidth: real): real {
        const centred = (root.width - itemWidth + root.rightMargin - root.leftMargin) / 2;
        return Math.max(0, Math.min(root.width - itemWidth, centred));
    }

    function clearSideColumnX(baseX: real, itemWidth: real): real {
        const column = root.sideColumnWidth;
        if (column <= 0)
            return baseX;
        const gap = Tokens.spacing.extraLarge;
        return root.sideColumnOnLeft ? Math.max(baseX, column + gap) : Math.min(baseX, root.width - column - itemWidth - gap);
    }

    function settledLauncherY(itemHeight: real): real {
        if (!root.launcherAtOsLogo) {
            const bottomMargin = root.launcherDetached ? Math.max(0, (root.height - itemHeight) / 2) : 0;
            return root.height - itemHeight - bottomMargin;
        }
        if (bar.position === "top")
            return 0;
        if (bar.position === "bottom")
            return root.height - itemHeight;
        return Math.max(0, Math.min(root.height - itemHeight, root.osLogoPos.y - itemHeight / 2));
    }

    function updateOsLogoPos(): void {
        const item = root.bar?.osIconItem;
        if (!item)
            return;
        root.osLogoPos = item.mapToItem(root, item.implicitWidth / 2, item.implicitHeight / 2);
    }

    function launcherHorizontalAnchor(panelX: real, panelWidth: real, areaWidth: real, barPos: string, atOsLogo: bool): string {
        if (!atOsLogo)
            return "center";
        if (barPos === "left" || barPos === "right")
            return barPos;
        const atLeft = panelX <= 0.5;
        const atRight = panelX + panelWidth >= areaWidth - 0.5;
        if (atLeft && atRight)
            return "both";
        if (atLeft)
            return "left";
        if (atRight)
            return "right";
        return "none";
    }

    anchors.fill: parent
    anchors.leftMargin: dockLeftOffset > 0 ? (bar.position === "left" ? barLeftOffset + dockLeftOffset : dockLeftOffset) : barLeftOffset
    anchors.rightMargin: dockRightOffset > 0 ? (bar.position === "right" ? barRightOffset + dockRightOffset : dockRightOffset) : barRightOffset
    anchors.topMargin: dockTopOffset > 0 ? (bar.position === "top" ? barTopOffset + dockTopOffset : dockTopOffset) : barTopOffset
    anchors.bottomMargin: dockBottomOffset > 0 ? (bar.position === "bottom" ? barBottomOffset + dockBottomOffset : dockBottomOffset) : barBottomOffset

    states: [
        State {
            name: "right"
            when: bar.position === "right"

            AnchorChanges {
                target: osdWrapper
                anchors.left: parent.left
                anchors.right: undefined
            }
            AnchorChanges {
                target: osd
                anchors.left: parent.left
                anchors.right: undefined
            }
            AnchorChanges {
                target: sessionWrapper
                anchors.left: parent.left
                anchors.right: undefined
            }
            AnchorChanges {
                target: session
                anchors.left: parent.left
                anchors.right: undefined
            }
            AnchorChanges {
                target: utilities
                anchors.left: parent.left
                anchors.right: undefined
            }
            AnchorChanges {
                target: sidebar
                anchors.left: parent.left
                anchors.right: undefined
            }
        },
        State {
            name: "bottom"
            when: bar.position === "bottom"

            AnchorChanges {
                target: utilities
                anchors.bottom: undefined
                anchors.top: parent.top
            }
            AnchorChanges {
                target: sidebar
                anchors.top: utilities.bottom
                anchors.bottom: parent.bottom
            }
            PropertyChanges {
                target: sidebar
                anchors.topMargin: -4
                anchors.bottomMargin: (root.notifAtBottom ? root.notifReservedHeight : 0)
                    + (sidebar.shouldPush ? popoutsWrapper.implicitHeight + sidebar.pushSpacing : 0)
            }
        }
    ]

    onLauncherAtOsLogoChanged: {
        if (launcherAtOsLogo)
            updateOsLogoPos();
    }

    Connections {
        function onLauncherChanged(): void {
            if (root.visibilities.launcher && root.launcherAtOsLogo)
                root.updateOsLogoPos();
        }

        target: root.visibilities
    }

    Connections {
        function onPositionChanged(): void {
            if (root.launcherAtOsLogo)
                Qt.callLater(root.updateOsLogoPos);
        }

        target: root.bar
    }

    Behavior on anchors.leftMargin {
        Anim {}
    }

    Behavior on anchors.rightMargin {
        Anim {}
    }

    Behavior on anchors.topMargin {
        Anim {}
    }

    Behavior on anchors.bottomMargin {
        Anim {}
    }

    Item {
        id: osdWrapper

        property string vAnchor: "center"
        property string hAnchor: bar.position === "right" ? "left" : "right"

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.leftMargin: bar.position === "right" ? sidebar.width * (1 - sidebar.offsetScale) + session.width * (1 - session.offsetScale) : 0
        anchors.rightMargin: bar.position !== "right" ? sidebar.width * (1 - sidebar.offsetScale) + session.width * (1 - session.offsetScale) : 0
        clip: sidebar.visible || session.visible
        implicitWidth: osd.implicitWidth * (1 - osd.offsetScale)
        implicitHeight: osd.implicitHeight
        visible: osd.offsetScale < 1

        Osd.Wrapper {
            id: osd

            screen: root.screen
            visibilities: root.visibilities
            sidebarOrSessionVisible: sidebar.visible || session.visible
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }
    Item {
        id: sessionWrapper

        property string vAnchor: "center"
        property string hAnchor: bar.position === "right" ? "left" : "right"

        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.leftMargin: bar.position === "right" ? sidebar.width * (1 - sidebar.offsetScale) : 0
        anchors.rightMargin: bar.position !== "right" ? sidebar.width * (1 - sidebar.offsetScale) : 0
        clip: sidebar.visible
        implicitWidth: session.implicitWidth * (1 - session.offsetScale)
        implicitHeight: session.implicitHeight
        visible: session.offsetScale < 1

        Session.Wrapper {
            id: session

            visibilities: root.visibilities
            sidebarVisible: sidebar.visible
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
        }
    }
    Launcher.Wrapper {
        id: launcher

        property string vAnchor: {
            if (root.launcherDetached)
                return "center";
            if (root.launcherAtOsLogo)
                return (bar.position === "top" || bar.position === "bottom") ? bar.position : "none";
            return "bottom";
        }
        property string hAnchor: root.launcherHorizontalAnchor(launcher.x, launcher.width, root.width, bar.position, root.launcherAtOsLogo)
        readonly property bool avatarAtBottom: {
            if (launcher.vAnchor === "top")
                return true;
            if (launcher.vAnchor === "bottom" || launcher.avatarSize <= 0)
                return false;
            const halfAvatar = launcher.avatarSize / 2;
            const settledH = launcher.implicitHeight;
            const roomAbove = root.settledLauncherY(settledH);
            const roomBelow = root.height - (roomAbove + settledH);
            return roomAbove < halfAvatar && roomBelow > roomAbove;
        }

        screen: root.screen
        visibilities: root.visibilities
        panels: root
        detached: root.launcherDetached
        anchoredToOsLogo: root.launcherAtOsLogo
        x: {
            if (!root.launcherAtOsLogo)
                return root.clearSideColumnX(root.windowCentredX(width), width) + (!root.launcherDetached && launcher.isLampActive ? (launcher.edgePanelCenterX - launcher.screenCenterX) * launcher.offsetScale : 0);
            if (bar.position === "left")
                return -width * offsetScale;
            if (bar.position === "right")
                return parent.width - width * (1 - offsetScale);
            return root.clearSideColumnX(Math.max(0, Math.min(parent.width - width, root.osLogoPos.x - width / 2)), width);
        }
        y: {
            if (!root.launcherAtOsLogo) {
                const bottomMargin = root.launcherDetached
                    ? Math.max(0, (parent.height - implicitHeight) / 2)
                    : (launcher.hasEdgePanelBottom ? 0 : -implicitHeight - 5) * offsetScale;
                return parent.height - height - bottomMargin;
            }
            if (bar.position === "top")
                return -height * offsetScale;
            if (bar.position === "bottom")
                return launcher.collapsesToBottom ? (parent.height - height) : (parent.height - height * (1 - offsetScale));
            return root.settledLauncherY(height);
        }
    }
    // Geometry for the circle the launcher's profile picture sits in. The
    // background is drawn in the window around this rect, so it can join the
    // launcher card through the blob group.
    Item {
        id: launcherAvatar

        property real radius: Tokens.rounding.full

        visible: launcher.avatarVisible
        width: launcher.avatarSize
        height: width
        x: launcher.x + (launcher.width - width) / 2
        y: launcher.avatarAtBottom
            ? (launcher.y + launcher.height - 4 + (4 - height / 2) * launcher.avatarOpenScale)
            : (launcher.y + 4 - (height / 2 + 4) * launcher.avatarOpenScale)
    }
    Dashboard.Wrapper {
        id: dashboard

        property string vAnchor: "top"
        property string hAnchor: "center"

        screen: root.screen
        panels: root
        screenState: root.screenState
        visibilities: root.visibilities
        // Centred on the room the side column leaves, not on the whole window: the sidebar
        // and the utilities drawer are open in a column of their own, and a dashboard
        // centred across them has its right edge under their cards. The anchor is written
        // out because the centre moves with that column while it slides in.
        x: {
            const centred = root.windowCentredX(width);
            const column = root.sideColumnWidth;
            if (column <= 0)
                return centred;
            const gap = Tokens.spacing.extraLarge;
            return root.sideColumnOnLeft ? Math.max(centred, column + gap) : Math.min(centred, parent.width - column - width - gap);
        }
        anchors.top: parent.top
    }
    BarPopouts.ClipWrapper {
        id: popoutsWrapper

        property string vAnchor: (activePanel.position === "top" || activePanel.position === "bottom") ? activePanel.position : "none"
        property string hAnchor: (activePanel.position === "left" || activePanel.position === "right") ? activePanel.position : "none"

        backed: root.popoutCoversNotifications
        screen: root.screen
        bar: root.bar
        dockPanel: root.dockPanel
        borderThickness: root.borderThickness
        visibilities: root.visibilities
    }
    Notifications.Wrapper {
        id: notifications

        readonly property string _notifV: root.notifPosition.split("-")[0]
        readonly property string _notifH: root.notifPosition.split("-")[1]
        property real popoutInset: root.notifPopoutInset
        property string vAnchor: _notifV
        property string hAnchor: _notifH

        visibilities: root.visibilities
        screen: root.screen
        sidebarPanel: sidebar
        room: root.notifRoom

        width: implicitWidth
        height: implicitHeight

        x: {
            if (_notifH === "left") return 0;
            if (_notifH === "right") return Math.max(0, parent.width - implicitWidth);
            return Math.max(0, (parent.width - implicitWidth) / 2);
        }
        y: {
            if (_notifV === "top") return popoutInset;
            return Math.max(0, parent.height - implicitHeight - popoutInset);
        }

        Behavior on popoutInset {
            Anim {}
        }
    }
    Utilities.Wrapper {
        id: utilities

        property string vAnchor: bar.position === "bottom" ? "top" : "bottom"
        property string hAnchor: bar.position === "right" ? "left" : "right"

        visibilities: root.visibilities
        sidebar: sidebar
        popouts: popoutsWrapper.content
        anchors.bottom: parent.bottom
        anchors.right: parent.right
    }
    Toasts.Toasts {
        id: toasts

        readonly property string corner: Corner.resolve(GlobalConfig.utilities.toasts.position, bar.position)
        readonly property bool sidebarOnRight: sidebar.hAnchor === "right"
        readonly property real sidebarInset: sidebar.visible && Corner.isLeft(toasts.corner) !== toasts.sidebarOnRight ? sidebar.width : 0
        readonly property real drawerInset: utilities.visible && utilities.vAnchor === "bottom" ? utilities.implicitHeight : 0

        fromTop: Corner.isTop(toasts.corner)
        fromLeft: Corner.isLeft(toasts.corner)
        visibilities: root.visibilities
        anchors.top: Corner.isTop(toasts.corner) ? parent.top : undefined
        anchors.bottom: Corner.isTop(toasts.corner) ? undefined : parent.bottom
        anchors.left: Corner.isLeft(toasts.corner) ? parent.left : undefined
        anchors.right: Corner.isLeft(toasts.corner) ? undefined : parent.right
        anchors.topMargin: Tokens.padding.medium
        anchors.leftMargin: Tokens.padding.medium + (Corner.isLeft(toasts.corner) ? toasts.sidebarInset : 0)
        anchors.rightMargin: Tokens.padding.medium + (Corner.isLeft(toasts.corner) ? 0 : toasts.sidebarInset)
        anchors.bottomMargin: Tokens.padding.medium + (Corner.isTop(toasts.corner) ? 0 : toasts.drawerInset)
    }
    Sidebar.Wrapper {
        id: sidebar

        property string vAnchor: "bottom"
        property string hAnchor: bar.position === "right" ? "left" : "right"
        property bool shouldPush: root.popoutIntersectsSidebar && !popoutsWrapper.content.isDockPopout
        readonly property real pushSpacing: popoutsWrapper.content.implicitWidth <= Visibilities.sidebarWidthFor(Tokens.sizes.sidebar.width) + 1 ? 0 : Tokens.spacing.extraLarge

        visibilities: root.visibilities
        popouts: popoutsWrapper.content
        utilities: utilities
        followsPopout: shouldPush
        anchors.top: parent.top
        anchors.bottom: utilities.top
        anchors.right: parent.right
        anchors.topMargin: root.notifAtTop
            ? (root.notifReservedHeight + ((bar.position === "top" && shouldPush) ? popoutsWrapper.implicitHeight + sidebar.pushSpacing : 0))
            : ((bar.position === "top" && shouldPush) ? (popoutsWrapper.implicitHeight + sidebar.pushSpacing) : 0)
        anchors.bottomMargin: (bar.position === "bottom" && shouldPush) ? (popoutsWrapper.implicitHeight + sidebar.pushSpacing) : 0
    }
    Overview.Wrapper {
        id: overview

        property string vAnchor: "center"
        property string hAnchor: "center"
        property var animConfig: root.overviewAnimConfig

        screen: root.screen
        visibilities: root.visibilities
        panels: root
    }
    FloatingOsd.FloatingOsd {
        id: floatingOsd

        screen: root.screen
        bar: root.bar
    }
}
