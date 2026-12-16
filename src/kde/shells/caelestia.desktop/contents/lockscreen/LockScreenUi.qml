import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects

import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.workspace.components as PW
import org.kde.plasma.private.keyboardindicator as KeyboardIndicator
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.kirigami as Kirigami
import org.kde.kscreenlocker as ScreenLocker

import org.kde.plasma.private.sessions
import Caelestia
import Caelestia.Services

import "components"

Item {
    id: lockScreenUi

    readonly property real lockHeight: Math.min(width, height)
    readonly property real lockLong: lockHeight * 0.7 * (16.0 / 9.0)
    readonly property real lockShort: lockHeight * 0.7
    readonly property real centerScale: Math.max(0.65, lockHeight / 1080)
    readonly property real centerWidth: 400 * centerScale
    readonly property real passwordPillWidth: 300 * centerScale
    readonly property bool isPortrait: height > width * 1.2
    property bool use12h: Qt.locale().timeFormat(Locale.ShortFormat).toLowerCase().indexOf("a") !== -1
    property bool isCaelestiaMode: false
    property bool recolourLogo: true
    property bool hideNotifs: false
    property bool enableFprint: true
    property int maxFprintTries: 3
    readonly property alias fprintTries: authHandler.fprintTries
    property bool enableFaceAuth: true
    property string faceAuthProvider: "howdy"
    property int maxFaceAuthTries: 3
    property bool triggerFaceAuthOnWake: true
    property bool faceBinaryAvailable: false
    property bool facePamConfigured: false
    property bool faceKscreenlockerEnabled: false
    property bool faceStatusLoaded: false
    property bool faceSessionPrepared: false
    property bool faceAutoStartRequested: false
    readonly property alias faceTries: authHandler.faceTries
    readonly property bool faceConfiguredReady: lockScreenUi.faceBinaryAvailable
        && lockScreenUi.facePamConfigured && lockScreenUi.faceKscreenlockerEnabled
    property int profilePicShape: 13
    property bool rotateProfilePic: false
    property var sessionIcons: ({})
    property bool showSleep: true
    property bool showHibernate: false
    property bool showSwitchUser: true
    property bool showLogout: true
    property bool showReboot: false
    property bool showShutdown: false
    property bool blurWallpaper: false
    property bool animateTransitions: true
    property bool configLoaded: false
    property var wallpaperItem: null
    property bool showOnThisOutput: true
    readonly property bool monitorResolved: LockScreenMonitors.resolved
    readonly property bool frosted: !lockScreenUi.showOnThisOutput

    property bool fprintEnrolled: false
    readonly property bool fprintSupported: enableFprint && Boolean(authenticator.authenticatorTypes & ScreenLocker.Authenticator.Fingerprint)
    readonly property bool hasFingerprint: fprintSupported && fprintEnrolled && (fprintTries < maxFprintTries)
    readonly property bool fprintDisabledDueToTries: fprintSupported && fprintEnrolled && (fprintTries >= maxFprintTries)
    readonly property bool hasFace: authHandler.faceAvailable
    readonly property bool faceActive: authHandler.faceActive
    readonly property bool faceDisabledDueToTries: authHandler.faceDisabledDueToTries

    readonly property real bgRadius: 42 * (lockHeight / 1080)
    readonly property real bgMargin: 16 * (lockHeight / 1080)
    readonly property real cardRadius: bgRadius - bgMargin

    readonly property color clCardBg: alterColour(clSurfaceContainer, 0.60, 1)
    readonly property color clCardBgHigh: alterColour(clSurfaceContainerHigh, 0.60, 1)

    property color clSurface: "#0a0f0f"
    property color clSurfaceFg: "#dce8e6"
    property color clSurfaceContainer: "#131b1a"
    property color clSurfaceContainerHigh: "#192120"
    property color clSurfaceContainerHighest: "#1d2827"
    property color clPrimary: "#9bd0cc"
    property color clSecondary: "#b0ccc9"
    property color clPrimaryFg: "#0d4845"
    property color clError: "#fa746f"
    property color clSurfaceVariantFg: "#a2adac"
    property color clPrimaryContainer: "#255b58"
    property color clSecondaryContainer: "#27403e"
    property color clTertiary: "#d5efff"
    property color clOnTertiary: "#2e5c72"
    property color clOutline: "#6d7876"

    property var clTerms: []

    readonly property bool isAuthenticating: authHandler.isAuthenticating
    readonly property var activePasswordPill: isPortrait ? portraitPasswordPill : passwordPill
    property string authMessage: ""
    property bool viewVisible: true
    property bool ready: false
    property real introContentOpacity: 0
    property real transitionCenterScale: 1.0
    property real transitionCenterOpacity: 1.0
    property real transitionSideOpacity: 1.0
    property real transitionSideOffset: 0.0
    property bool introStarted: false
    property int renderedFrames: 0

    function maybeAutoStartFace() {
        if (!ready || !viewVisible || !configLoaded || !monitorResolved || !faceStatusLoaded)
            return;
        if (!lockScreenUi.showOnThisOutput)
            return;
        if (!lockScreenUi.faceSessionPrepared) {
            lockScreenUi.faceSessionPrepared = true;
            authHandler.prepareFaceSession();
        }
        if (lockScreenUi.faceAutoStartRequested)
            return;
        if (lockScreenUi.activePasswordPill && lockScreenUi.activePasswordPill.text.length > 0)
            return;
        lockScreenUi.faceAutoStartRequested = true;
        if (authHandler.faceAvailable)
            authHandler.startFaceAuth();
    }

    function refreshFaceStatus() {
        if (!lockScreenUi.configLoaded)
            return;
        lockScreenUi.faceStatusLoaded = false;
        if (!lockScreenUi.enableFaceAuth) {
            lockScreenUi.faceBinaryAvailable = false;
            lockScreenUi.facePamConfigured = false;
            lockScreenUi.faceKscreenlockerEnabled = false;
            lockScreenUi.faceStatusLoaded = true;
            lockScreenUi.maybeAutoStartFace();
            return;
        }
        var provider = lockScreenUi.faceAuthProvider === "visage" ? "visage" : "howdy";
        faceStatusLoader.connectSource("/bin/sh \"" + lockScreenUi.faceStatusScriptPath + "\" " + provider);
    }

    function handlePasswordEdited() {
        lockScreenUi.faceAutoStartRequested = true;
        authHandler.passwordEdited();
    }

    function beginVisibleSession() {
        if (!ready || !viewVisible || !configLoaded || !monitorResolved)
            return;
        if (!lockScreenUi.showOnThisOutput) {
            authHandler.ensureAuthenticating();
            return;
        }
        if (!introStarted) {
            introStarted = true;
            if (animateTransitions) {
                transitionCenterScale = 0.90;
                transitionCenterOpacity = 0.0;
                transitionSideOpacity = 0.0;
                transitionSideOffset = 36 * centerScale;
                lockIntro.start();
            } else {
                introContentOpacity = 1;
                transitionCenterScale = 1.0;
                transitionCenterOpacity = 1.0;
                transitionSideOpacity = 1.0;
                transitionSideOffset = 0.0;
            }
        }
        lockScreenUi.maybeAutoStartFace();
        authHandler.ensureAuthenticating();
    }

    onReadyChanged: beginVisibleSession()
    onViewVisibleChanged: beginVisibleSession()
    onConfigLoadedChanged: beginVisibleSession()
    onMonitorResolvedChanged: beginVisibleSession()
    onShowOnThisOutputChanged: beginVisibleSession()
    onFaceStatusLoadedChanged: lockScreenUi.maybeAutoStartFace()

    readonly property string sysinfoScriptPath: {
        var url = Qt.resolvedUrl("scripts/sysinfo.py").toString();
        return url.startsWith("file://") ? url.slice(7) : url;
    }

    readonly property string faceStatusScriptPath: {
        var url = Qt.resolvedUrl("scripts/face-auth-status.sh").toString();
        return url.startsWith("file://") ? url.slice(7) : url;
    }

    readonly property int liveCpu: Math.round((Cpu.percentage ?? 0) * 100)
    readonly property int liveTemp: Math.round(Cpu.temperature ?? 0)
    readonly property int liveRam: Math.round((Memory.percentage ?? 0) * 100)
    readonly property int liveDisk: Math.round((Storage.percentage ?? 0) * 100)
    property var liveMedia: ({})
    property var greetingInfo: getGreeting()

    function getLuminance(c) {
        if (!c || (c.r === 0 && c.g === 0 && c.b === 0)) return 0;
        return Math.sqrt(0.299 * (c.r * c.r) + 0.587 * (c.g * c.g) + 0.114 * (c.b * c.b));
    }

    function alterColour(c, a, layer) {
        if (!c) return Qt.rgba(0.15, 0.15, 0.15, a);
        var luminance = getLuminance(c);
        if (luminance === 0) return Qt.rgba(0.12, 0.12, 0.12, a);
        var offset = 0.3 * (1 - 0.7) * 1.5;
        var scale = (luminance + offset) / luminance;
        var r = Math.max(0, Math.min(1, c.r * scale));
        var g = Math.max(0, Math.min(1, c.g * scale));
        var b = Math.max(0, Math.min(1, c.b * scale));
        return Qt.rgba(r, g, b, a);
    }

    function getGreeting() {
        var hour = new Date().getHours();
        if (hour >= 5 && hour < 12) return { greeting: qsTr("Good morning"), icon: "sunny", iconColor: lockScreenUi.clPrimary };
        if (hour >= 12 && hour < 17) return { greeting: qsTr("Good afternoon"), icon: "light_mode", iconColor: lockScreenUi.clPrimary };
        if (hour >= 17 && hour < 22) return { greeting: qsTr("Good evening"), icon: "routine", iconColor: lockScreenUi.clSecondary };
        return { greeting: qsTr("Good night"), icon: "bedtime", iconColor: lockScreenUi.clPrimary };
    }

    function handleMessage(msg) { authHandler.handleMessage(msg); }

    function startLogin(pass) {
        msgExitAnim.stop();
        msgAppearAnim.stop();
        msgFlashAnim.stop();
        errorText.visible = false;
        portraitErrorText.visible = false;
        errorText.opacity = 0;
        portraitErrorText.opacity = 0;
        lockScreenUi.authMessage = "";
        if ((!pass || pass.length === 0) && authHandler.startFaceAuth())
            return;
        authHandler.startLogin(pass);
    }

    function ensureAuthenticating() {
        authHandler.ensureAuthenticating();
    }

    ServiceRef { service: Cpu }
    ServiceRef { service: Memory }
    ServiceRef { service: Storage }
    ServiceRef { service: Weather }

    Timer {
        id: readyTimer

        interval: 1200
        running: true
        onTriggered: lockScreenUi.ready = true
    }

    Timer {
        interval: 1500
        running: !lockScreenUi.configLoaded
        onTriggered: {
            lockScreenUi.configLoaded = true;
            lockScreenUi.refreshFaceStatus();
        }
    }

    Timer {
        interval: 1500
        running: !lockScreenUi.faceStatusLoaded
        onTriggered: {
            if (!lockScreenUi.faceStatusLoaded)
                lockScreenUi.faceStatusLoaded = true;
        }
    }

    Connections {
        target: lockScreenUi.Window.window

        ignoreUnknownSignals: true

        function onFrameSwapped() {
            if (lockScreenUi.ready)
                return;
            if (++lockScreenUi.renderedFrames >= 2)
                lockScreenUi.ready = true;
        }
    }

    Plasma5Support.DataSource {
        id: schemeLoader

        engine: "executable"
        connectedSources: ["cat ~/.local/state/caelestia/scheme.json 2>/dev/null"]
        onNewData: (source, data) => {
            var stdout = data["stdout"] || "";
            disconnectSource(source);
            if (!stdout) return;
            try {
                var d = JSON.parse(stdout);
                var c = d.colours || d;
                if (c.surface) clSurface = "#" + c.surface;
                if (c.onSurface) clSurfaceFg = "#" + c.onSurface;
                if (c.surfaceContainer) clSurfaceContainer = "#" + c.surfaceContainer;
                if (c.surfaceContainerHigh) clSurfaceContainerHigh = "#" + c.surfaceContainerHigh;
                if (c.surfaceContainerHighest) clSurfaceContainerHighest = "#" + c.surfaceContainerHighest;
                if (c.primary) clPrimary = "#" + c.primary;
                if (c.secondary) clSecondary = "#" + c.secondary;
                if (c.onPrimary) clPrimaryFg = "#" + c.onPrimary;
                if (c.error) clError = "#" + c.error;
                if (c.onSurfaceVariant) clSurfaceVariantFg = "#" + c.onSurfaceVariant;
                if (c.primaryContainer) clPrimaryContainer = "#" + c.primaryContainer;
                if (c.secondaryContainer) clSecondaryContainer = "#" + c.secondaryContainer;
                if (c.tertiary) clTertiary = "#" + c.tertiary;
                if (c.onTertiary) clOnTertiary = "#" + c.onTertiary;
                if (c.outline) clOutline = "#" + c.outline;
                var terms = [];
                for (var i = 0; i < 8; i++) {
                    if (c["term" + i]) terms.push("#" + c["term" + i]);
                }
                if (terms.length > 0) lockScreenUi.clTerms = terms;
                lockScreenUi.greetingInfo = lockScreenUi.getGreeting();
            } catch(e) {}
        }
    }

    Plasma5Support.DataSource {
        id: configLoader

        engine: "executable"
        connectedSources: ["cat ~/.config/caelestia/shell.json 2>/dev/null"]
        onNewData: (source, data) => {
            var stdout = data["stdout"] || "";
            disconnectSource(source);

            var language = "system";
            if (!stdout) {
                Translations.language = language;
                lockScreenUi.configLoaded = true;
                lockScreenUi.refreshFaceStatus();
                return;
            }
            try {
                var cfg = JSON.parse(stdout);
                if (cfg.general && typeof cfg.general.language === "string")
                    language = cfg.general.language;
                var svc = cfg.services || {};
                if (typeof svc.useTwelveHourClock === "boolean")
                    lockScreenUi.use12h = svc.useTwelveHourClock;

                if (typeof cfg.caelestiaMode === "boolean")
                    lockScreenUi.isCaelestiaMode = cfg.caelestiaMode;
                else if (typeof svc.caelestiaMode === "boolean")
                    lockScreenUi.isCaelestiaMode = svc.caelestiaMode;
                else if (cfg.general && typeof cfg.general.caelestiaMode === "boolean")
                    lockScreenUi.isCaelestiaMode = cfg.general.caelestiaMode;

                var lk = cfg.lock || {};
                if (typeof lk.recolourLogo === "boolean")
                    lockScreenUi.recolourLogo = lk.recolourLogo;
                if (typeof lk.hideNotifs === "boolean")
                    lockScreenUi.hideNotifs = lk.hideNotifs;
                if (typeof lk.enableFprint === "boolean")
                    lockScreenUi.enableFprint = lk.enableFprint;
                if (typeof lk.maxFprintTries === "number")
                    lockScreenUi.maxFprintTries = lk.maxFprintTries;
                if (typeof lk.enableFaceAuth === "boolean")
                    lockScreenUi.enableFaceAuth = lk.enableFaceAuth;
                if (typeof lk.faceAuthProvider === "string")
                    lockScreenUi.faceAuthProvider = lk.faceAuthProvider.toLowerCase() === "visage" ? "visage" : "howdy";
                if (typeof lk.maxFaceAuthTries === "number")
                    lockScreenUi.maxFaceAuthTries = lk.maxFaceAuthTries;
                if (typeof lk.triggerFaceAuthOnWake === "boolean")
                    lockScreenUi.triggerFaceAuthOnWake = lk.triggerFaceAuthOnWake;
                if (typeof lk.profilePicShape === "number")
                    lockScreenUi.profilePicShape = lk.profilePicShape;
                if (typeof lk.rotateProfilePic === "boolean")
                    lockScreenUi.rotateProfilePic = lk.rotateProfilePic;
                if (typeof lk.blurWallpaper === "boolean")
                    lockScreenUi.blurWallpaper = lk.blurWallpaper;
                if (typeof lk.animateTransitions === "boolean")
                    lockScreenUi.animateTransitions = lk.animateTransitions;
                if (cfg.session && cfg.session.icons)
                    lockScreenUi.sessionIcons = cfg.session.icons;
                if (typeof lk.showSleep === "boolean")
                    lockScreenUi.showSleep = lk.showSleep;
                if (typeof lk.showHibernate === "boolean")
                    lockScreenUi.showHibernate = lk.showHibernate;
                if (typeof lk.showSwitchUser === "boolean")
                    lockScreenUi.showSwitchUser = lk.showSwitchUser;
                if (typeof lk.showLogout === "boolean")
                    lockScreenUi.showLogout = lk.showLogout;
                if (typeof lk.showReboot === "boolean")
                    lockScreenUi.showReboot = lk.showReboot;
                if (typeof lk.showShutdown === "boolean")
                    lockScreenUi.showShutdown = lk.showShutdown;
            } catch(e) {}
            Translations.language = language;
            lockScreenUi.configLoaded = true;
            lockScreenUi.refreshFaceStatus();
        }
    }

    Plasma5Support.DataSource {
        id: faceStatusLoader

        engine: "executable"
        connectedSources: []
        onNewData: (source, data) => {
            var stdout = data["stdout"] || "";
            disconnectSource(source);
            var providerAvailable = false;
            var pamAvailable = false;
            var faceEnabled = false;
            var lines = stdout.split("\n");
            for (var i = 0; i < lines.length; i++) {
                if (lines[i] === "PROVIDER=1")
                    providerAvailable = true;
                else if (lines[i] === "PAM=1")
                    pamAvailable = true;
                else if (lines[i] === "FACE=1")
                    faceEnabled = true;
            }
            lockScreenUi.faceBinaryAvailable = providerAvailable;
            lockScreenUi.facePamConfigured = pamAvailable;
            lockScreenUi.faceKscreenlockerEnabled = faceEnabled;
            lockScreenUi.faceStatusLoaded = true;
        }
    }

    Plasma5Support.DataSource {
        id: fprintEnrollmentLoader

        engine: "executable"
        connectedSources: ['fprintd-list "$(id -un)" 2>/dev/null']
        onNewData: (source, data) => {
            var stdout = data["stdout"] || "";
            disconnectSource(source);
            lockScreenUi.fprintEnrolled = stdout.indexOf("Fingerprints for user") !== -1 || /^ - #/m.test(stdout);
        }
    }

    Plasma5Support.DataSource {
        id: fetchLoader

        property var fetchInfo: null

        engine: "executable"
        connectedSources: ["python3 " + lockScreenUi.sysinfoScriptPath]
        onNewData: (source, data) => {
            var stdout = data["stdout"] || "";
            disconnectSource(source);
            if (!stdout) return;
            try {
                fetchInfo = JSON.parse(stdout);
            } catch(e) {}
        }
    }

    ShellCall {
        id: mprisSource

        onReplied: output => {
            try {
                const info = JSON.parse(output);
                if (info && typeof info === "object")
                    lockScreenUi.liveMedia = info;
            } catch (e) {}
        }
    }

    Timer {
        id: mprisTimer

        interval: 2000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: mprisSource.send("mpris status")
    }

    ShellCall {
        id: mediaActionSource

        readonly property var actions: ["previous", "playPause", "next"]

        function sendAction(action) {
            if (mediaActionSource.actions.includes(action))
                mediaActionSource.send("mpris " + action);
        }

        onReplied: mprisSource.send("mpris status")
    }

    NotifSync {
        id: notifSync

        active: !lockScreenUi.hideNotifs
    }

    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: lockScreenUi.greetingInfo = lockScreenUi.getGreeting()
    }

    AuthHandler {
        id: authHandler

        authenticatorTarget: (typeof authenticator !== "undefined") ? authenticator : null
        viewVisible: lockScreenUi.viewVisible && lockScreenUi.ready
        maxFprintTries: lockScreenUi.maxFprintTries
        faceAuthEnabled: lockScreenUi.enableFaceAuth
        facePamReady: lockScreenUi.faceConfiguredReady
        maxFaceAuthTries: lockScreenUi.maxFaceAuthTries
        triggerFaceAuthOnWake: lockScreenUi.triggerFaceAuthOnWake
        onShakeRequested: if (activePasswordPill) activePasswordPill.shake()
        onFocusSecretRequested: {
            if (activePasswordPill) {
                activePasswordPill.showPassword = false;
                activePasswordPill.forceActiveFocus();
            }
        }
        onSucceeded: {
            lockIntro.stop();
            if (lockScreenUi.animateTransitions)
                unlockIntro.restart();
            else
                Qt.quit();
        }
        onMessageChanged: msg => {
            if (msg) {
                msgExitAnim.stop();
                var wasEmpty = !lockScreenUi.authMessage;
                lockScreenUi.authMessage = msg;
                var isVisible = lockScreenUi.isPortrait ? (portraitErrorText && portraitErrorText.visible) : (errorText && errorText.visible);
                if (wasEmpty || !isVisible) {
                    msgAppearAnim.restart();
                }
            } else {
                msgAppearAnim.stop();
                msgFlashAnim.stop();
                msgExitAnim.start();
            }
        }
        onClearPasswordRequested: {
            if (passwordPill) passwordPill.clearPassword();
            if (portraitPasswordPill) portraitPasswordPill.clearPassword();
            if (typeof root !== "undefined" && typeof root.clearPassword === "function") root.clearPassword();
        }
        onNotificationRepeated: {
            msgExitAnim.stop();
            msgFlashAnim.restart();
            if (activePasswordPill) activePasswordPill.shake();
            if (typeof root !== "undefined" && typeof root.notificationRepeated === "function") root.notificationRepeated();
        }
    }

    SessionManagement {
        id: sessionManagement
    }

    KeyboardIndicator.KeyState {
        id: capsLockState

        key: Qt.Key_CapsLock
    }

    Connections {
        function onAboutToSuspend() { root.clearPassword(); authHandler.abortFaceAuth(); }
        function onResumingFromSuspend() { authHandler.triggerFaceOnWake(); }

        target: sessionManagement
    }

    Connections {
        function onClearPassword() {
            if (passwordPill) passwordPill.clearPassword();
            if (portraitPasswordPill) portraitPasswordPill.clearPassword();
        }

        target: root
    }

    SequentialAnimation {
        id: msgAppearAnim

        onFinished: msgFlashAnim.start()

        PropertyAction { target: errorText; property: "visible"; value: true }
        PropertyAction { target: portraitErrorText; property: "visible"; value: true }

        ParallelAnimation {
            NumberAnimation { target: errorText; property: "scale"; from: 0.7; to: 1; duration: 300; easing.type: Easing.OutCubic }
            NumberAnimation { target: errorText; property: "opacity"; from: 0; to: 1; duration: 300; easing.type: Easing.OutCubic }
            NumberAnimation { target: portraitErrorText; property: "scale"; from: 0.7; to: 1; duration: 300; easing.type: Easing.OutCubic }
            NumberAnimation { target: portraitErrorText; property: "opacity"; from: 0; to: 1; duration: 300; easing.type: Easing.OutCubic }
        }
    }

    SequentialAnimation {
        id: msgFlashAnim

        loops: 2

        ParallelAnimation {
            SequentialAnimation {
                NumberAnimation { target: errorText; property: "opacity"; to: 0.3; duration: 150 }
                NumberAnimation { target: errorText; property: "opacity"; to: 1; duration: 150 }
            }

            SequentialAnimation {
                NumberAnimation { target: portraitErrorText; property: "opacity"; to: 0.3; duration: 150 }
                NumberAnimation { target: portraitErrorText; property: "opacity"; to: 1; duration: 150 }
            }
        }
    }

    SequentialAnimation {
        id: msgExitAnim

        onFinished: {
            lockScreenUi.authMessage = "";
            if (typeof root !== "undefined" && typeof root.notification !== "undefined") {
                root.notification = "";
            }
        }

        ParallelAnimation {
            NumberAnimation { target: errorText; property: "scale"; to: 0.7; duration: 400; easing.type: Easing.InOutQuad }
            NumberAnimation { target: errorText; property: "opacity"; to: 0; duration: 400; easing.type: Easing.InOutQuad }
            NumberAnimation { target: portraitErrorText; property: "scale"; to: 0.7; duration: 400; easing.type: Easing.InOutQuad }
            NumberAnimation { target: portraitErrorText; property: "opacity"; to: 0; duration: 400; easing.type: Easing.InOutQuad }
        }

        PropertyAction { target: errorText; property: "visible"; value: false }
        PropertyAction { target: portraitErrorText; property: "visible"; value: false }
    }

    FastBlur {
        id: wallpaperBlur

        anchors.fill: parent
        source: lockScreenUi.wallpaperItem
        radius: 64
        visible: false
    }

    Item {
        id: fullWallpaperBlurOverlay

        anchors.fill: parent
        visible: lockScreenUi.frosted || lockScreenUi.blurWallpaper || opacity > 0
        opacity: lockScreenUi.frosted || lockScreenUi.blurWallpaper || !lockScreenUi.ready ? 1 : 0
        scale: lockScreenUi.ready ? 1 : 1.04

        Behavior on opacity {
            NumberAnimation { duration: LockScreenConfig.animSlow; easing.type: Easing.OutCubic }
        }

        Behavior on scale {
            NumberAnimation { duration: LockScreenConfig.animSlow; easing.type: Easing.OutCubic }
        }

        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: wallpaperBlur
            live: true
        }

        Rectangle {
            anchors.fill: parent
            visible: lockScreenUi.frosted || !lockScreenUi.blurWallpaper
            color: lockScreenUi.clSurface
            opacity: lockScreenUi.frosted ? 0.50 : 0.45
        }
    }

    Rectangle {
        id: introTile
        z: 10
        anchors.centerIn: parent
        width: 110 * lockScreenUi.centerScale
        height: width
        radius: 28 * lockScreenUi.centerScale
        scale: 0
        opacity: 1
        color: lockScreenUi.clCardBg
        border.width: 1
        border.color: Qt.rgba(lockScreenUi.clSurfaceVariantFg.r, lockScreenUi.clSurfaceVariantFg.g, lockScreenUi.clSurfaceVariantFg.b, 0.22)
        visible: lockScreenUi.showOnThisOutput && lockScreenUi.ready && opacity > 0

        Text {
            id: introLockIcon
            anchors.centerIn: parent
            text: "\ue897"
            color: lockScreenUi.clPrimary
            font.family: LockScreenConfig.fontIcon
            font.pixelSize: 48 * lockScreenUi.centerScale
        }
    }

    SequentialAnimation {
        id: lockIntro

        PropertyAction { target: introLockIcon; property: "text"; value: "\ue897" }
        ParallelAnimation {
            NumberAnimation { target: introTile; property: "scale"; to: 1; duration: 260; easing.type: Easing.OutBack }
            NumberAnimation { target: introTile; property: "rotation"; from: -180; to: 0; duration: 260; easing.type: Easing.OutCubic }
        }
        ParallelAnimation {
            NumberAnimation { target: introTile; property: "width"; to: lockScreenUi.isPortrait ? portraitContent.width : landscapeContent.width; duration: 460; easing.type: Easing.OutCubic }
            NumberAnimation { target: introTile; property: "height"; to: lockScreenUi.isPortrait ? portraitContent.height : landscapeContent.height; duration: 460; easing.type: Easing.OutCubic }
            NumberAnimation { target: introTile; property: "radius"; to: lockScreenUi.bgRadius; duration: 460; easing.type: Easing.OutCubic }
            NumberAnimation { target: introLockIcon; property: "rotation"; from: 0; to: 180; duration: 240; easing.type: Easing.InCubic }
            NumberAnimation { target: introLockIcon; property: "opacity"; to: 0; duration: 200; easing.type: Easing.OutCubic }
            SequentialAnimation {
                PauseAnimation { duration: 120 }
                ParallelAnimation {
                    NumberAnimation { target: lockScreenUi; property: "introContentOpacity"; to: 1; duration: 260; easing.type: Easing.OutCubic }
                    NumberAnimation { target: introTile; property: "opacity"; to: 0; duration: 260; easing.type: Easing.OutCubic }
                }
            }
            SequentialAnimation {
                PauseAnimation { duration: 160 }
                ParallelAnimation {
                    NumberAnimation { target: lockScreenUi; property: "transitionCenterOpacity"; to: 1; duration: 300; easing.type: Easing.OutCubic }
                    NumberAnimation { target: lockScreenUi; property: "transitionCenterScale"; to: 1.0; duration: 340; easing.type: Easing.OutBack }
                    NumberAnimation { target: lockScreenUi; property: "transitionSideOpacity"; to: 1; duration: 520; easing.type: Easing.OutCubic }
                    NumberAnimation { target: lockScreenUi; property: "transitionSideOffset"; to: 0; duration: 600; easing.type: Easing.OutCubic }
                }
            }
        }
    }

    SequentialAnimation {
        id: unlockIntro

        PropertyAction { target: introLockIcon; property: "text"; value: "\ue898" }
        PropertyAction { target: introLockIcon; property: "rotation"; value: 0 }
        PropertyAction { target: introLockIcon; property: "opacity"; value: 0 }
        PropertyAction { target: introTile; property: "visible"; value: true }
        PropertyAction { target: introTile; property: "scale"; value: 1 }
        PropertyAction { target: introTile; property: "rotation"; value: 0 }
        ParallelAnimation {
            NumberAnimation { target: lockScreenUi; property: "transitionSideOpacity"; to: 0; duration: 300; easing.type: Easing.InCubic }
            NumberAnimation { target: lockScreenUi; property: "transitionSideOffset"; to: 36 * lockScreenUi.centerScale; duration: 360; easing.type: Easing.InCubic }
            NumberAnimation { target: lockScreenUi; property: "transitionCenterOpacity"; to: 0; duration: 200; easing.type: Easing.InCubic }
            NumberAnimation { target: lockScreenUi; property: "transitionCenterScale"; to: 0.90; duration: 220; easing.type: Easing.InCubic }
            NumberAnimation { target: lockScreenUi; property: "introContentOpacity"; to: 0; duration: 360; easing.type: Easing.InCubic }
            NumberAnimation { target: introTile; property: "opacity"; to: 1; duration: 180; easing.type: Easing.OutCubic }
            NumberAnimation { target: introTile; property: "width"; to: 110 * lockScreenUi.centerScale; duration: 360; easing.type: Easing.InOutCubic }
            NumberAnimation { target: introTile; property: "height"; to: 110 * lockScreenUi.centerScale; duration: 360; easing.type: Easing.InOutCubic }
            NumberAnimation { target: introTile; property: "radius"; to: 28 * lockScreenUi.centerScale; duration: 360; easing.type: Easing.InOutCubic }
            SequentialAnimation {
                PauseAnimation { duration: 140 }
                NumberAnimation { target: introLockIcon; property: "opacity"; to: 1; duration: 160 }
            }
        }
        ParallelAnimation {
            NumberAnimation { target: introTile; property: "scale"; to: 0; duration: 220; easing.type: Easing.InCubic }
            NumberAnimation { target: introTile; property: "rotation"; to: -180; duration: 220; easing.type: Easing.InCubic }
        }
        ScriptAction { script: Qt.quit() }
    }

    FocusScope {
        id: lockScreenRoot

        anchors.fill: parent
        focus: true
        opacity: lockScreenUi.showOnThisOutput && lockScreenUi.ready ? lockScreenUi.introContentOpacity : 0.0
        scale: 0.98 + 0.02 * lockScreenUi.introContentOpacity

        Keys.onPressed: event => {
            authHandler.ensureAuthenticating();
            if (activePasswordPill) activePasswordPill.forceActiveFocus();
            event.accepted = false;
        }
        Keys.onEscapePressed: {
            root.clearPassword();
        }

        Behavior on opacity {
            enabled: !lockScreenUi.animateTransitions
            NumberAnimation { duration: 400; easing.type: Easing.OutCubic }
        }

        Behavior on scale {
            enabled: !lockScreenUi.animateTransitions
            NumberAnimation { duration: LockScreenConfig.animSlow; easing.type: Easing.OutCubic }
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.ArrowCursor
            onPressed: mouse => {
                authHandler.ensureAuthenticating();
                if (activePasswordPill) {
                    activePasswordPill.forceActiveFocus();
                    activePasswordPill.collapseInput();
                }
                mouse.accepted = false;
            }
        }

        Item {
            Timer {
                property int n: 0

                interval: 300
                repeat: true
                running: true
                onTriggered: {
                    if (activePasswordPill) activePasswordPill.forceActiveFocus();
                    if (++n >= 10) repeat = false;
                }
            }
        }

        Item {
            id: landscapeContent

            readonly property real innerHeight: height - 2 * lockScreenUi.bgMargin
            readonly property real colSpacing: 16 * lockScreenUi.centerScale
            readonly property real leftCardPool: innerHeight - 2 * colSpacing
            readonly property real rightCardPool: innerHeight - 1 * colSpacing

            readonly property real centerSpacing: innerHeight >= 680
                ? Math.round(18 * lockScreenUi.centerScale)
                : (innerHeight >= 560 ? Math.round(10 * lockScreenUi.centerScale) : Math.max(6, Math.round(8 * lockScreenUi.centerScale)))
            readonly property real avatarHeightRatio: innerHeight >= 680 ? 0.36 : (innerHeight >= 560 ? 0.30 : 0.24)
            readonly property real avatarWidthRatio: innerHeight >= 680 ? 0.85 : (innerHeight >= 560 ? 0.75 : 0.60)
            readonly property real avatarSize: Math.min(lockScreenUi.centerWidth * avatarWidthRatio, innerHeight * avatarHeightRatio)
            readonly property real avatarMargin: innerHeight >= 680 ? Math.max(6, 8 * lockScreenUi.centerScale) : (innerHeight >= 560 ? 4 : 2)
            readonly property real centerItemMargin: innerHeight >= 680 ? Math.max(4, 6 * lockScreenUi.centerScale) : (innerHeight >= 560 ? 2 : 0)

            anchors.centerIn: parent
            width: lockScreenUi.lockLong
            height: lockScreenUi.lockShort
            visible: !lockScreenUi.isPortrait
            clip: true

            Behavior on height {
                enabled: lockScreenUi.ready

                NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
            }

            Item {
                anchors.fill: lockBg
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle { width: lockBg.width; height: lockBg.height; radius: lockBg.radius }
                }

                ShaderEffectSource {
                    anchors.fill: parent
                    sourceItem: wallpaperBlur
                    sourceRect: Qt.rect(landscapeContent.x, landscapeContent.y, landscapeContent.width, landscapeContent.height)
                    live: true
                }

                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(lockScreenUi.clSurface.r, lockScreenUi.clSurface.g, lockScreenUi.clSurface.b, 0.50)
                }
            }

            Rectangle {
                id: lockBg

                anchors.fill: parent
                color: "transparent"
                border.color: Qt.rgba(lockScreenUi.clSurfaceVariantFg.r, lockScreenUi.clSurfaceVariantFg.g, lockScreenUi.clSurfaceVariantFg.b, 0.12)
                border.width: 1
                radius: lockScreenUi.bgRadius
            }

            RowLayout {
                id: landscapeLayout

                anchors.fill: parent
                anchors.margins: lockScreenUi.bgMargin
                spacing: 40 * (lockScreenUi.lockHeight / 1080)

                ColumnLayout {
                    Layout.alignment: Qt.AlignTop
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: landscapeContent.colSpacing

                    WeatherCard {
                        id: weatherCard
                        opacity: Math.pow(lockScreenUi.transitionSideOpacity, 0.8)
                        transform: Translate { x: -4 * lockScreenUi.transitionSideOffset; y: -2.4 * lockScreenUi.transitionSideOffset }

                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(landscapeContent.leftCardPool * 0.18)
                        implicitHeight: Layout.preferredHeight
                        cardRadius: lockScreenUi.cardRadius
                        centerScale: lockScreenUi.centerScale
                        clSurfaceContainer: lockScreenUi.clCardBg
                        clSurfaceFg: lockScreenUi.clSurfaceFg
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        clPrimary: lockScreenUi.clPrimary
                    }

                    CaelestiafetchCard {
                        id: fetchCard
                        opacity: Math.pow(lockScreenUi.transitionSideOpacity, 1.2)
                        transform: Translate { x: -4.5 * lockScreenUi.transitionSideOffset; y: 0 * lockScreenUi.transitionSideOffset }

                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(landscapeContent.leftCardPool * 0.35)
                        implicitHeight: Layout.preferredHeight
                        cardRadius: lockScreenUi.cardRadius
                        centerScale: lockScreenUi.centerScale
                        fetchInfo: fetchLoader.fetchInfo
                        clTerms: lockScreenUi.clTerms
                        recolourLogo: lockScreenUi.recolourLogo
                        clSurface: lockScreenUi.clSurface
                        clSurfaceContainer: lockScreenUi.clCardBg
                        clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                        clSurfaceContainerHighest: lockScreenUi.clSurfaceContainerHighest
                        clSurfaceFg: lockScreenUi.clSurfaceFg
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        clPrimary: lockScreenUi.clPrimary
                    }

                    MediaCard {
                        id: mediaCard
                        opacity: Math.pow(lockScreenUi.transitionSideOpacity, 1.5)
                        transform: Translate { x: -4 * lockScreenUi.transitionSideOffset; y: 2.4 * lockScreenUi.transitionSideOffset }

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: Math.max(0, landscapeContent.leftCardPool - weatherCard.Layout.preferredHeight - fetchCard.Layout.preferredHeight)
                        implicitHeight: Layout.preferredHeight
                        cardRadius: lockScreenUi.cardRadius
                        centerScale: lockScreenUi.centerScale
                        mediaInfo: lockScreenUi.liveMedia
                        clSurface: lockScreenUi.clSurface
                        clSurfaceContainer: lockScreenUi.clCardBg
                        clSurfaceFg: lockScreenUi.clSurfaceFg
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        clPrimary: lockScreenUi.clPrimary
                        onPreviousRequested: mediaActionSource.sendAction("previous")
                        onPlayPauseRequested: mediaActionSource.sendAction("playPause")
                        onNextRequested: mediaActionSource.sendAction("next")
                    }
                }

                Item {
                    id: centerColumnArea

                    Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
                    Layout.preferredWidth: lockScreenUi.centerWidth
                    Layout.fillWidth: false
                    Layout.fillHeight: true
                    opacity: lockScreenUi.transitionCenterOpacity
                    transform: Scale {
                        origin.x: centerColumnArea.width / 2
                        origin.y: centerColumnArea.height / 2
                        xScale: lockScreenUi.transitionCenterScale
                        yScale: lockScreenUi.transitionCenterScale
                    }

                    ColumnLayout {
                        id: centerMainColumn

                        anchors.centerIn: parent
                        width: parent.width
                        spacing: landscapeContent.centerSpacing

                        ClockWidget {
                            Layout.alignment: Qt.AlignHCenter
                            use12h: lockScreenUi.use12h
                            centerScale: lockScreenUi.centerScale
                            clPrimary: lockScreenUi.clPrimary
                            clSecondary: lockScreenUi.clSecondary
                            clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                            clSurfaceFg: lockScreenUi.clSurfaceFg
                            clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        }

                        ProfileAvatar {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: landscapeContent.avatarMargin
                            Layout.bottomMargin: landscapeContent.avatarMargin
                            implicitWidth: landscapeContent.avatarSize
                            implicitHeight: landscapeContent.avatarSize
                            Layout.preferredWidth: implicitWidth
                            Layout.preferredHeight: implicitHeight
                            centerScale: lockScreenUi.centerScale
                            profileShape: lockScreenUi.profilePicShape
                            rotateShape: lockScreenUi.rotateProfilePic
                            userImage: (typeof kscreenlocker_userImage !== "undefined" && kscreenlocker_userImage) ? kscreenlocker_userImage.toString() : ""
                            userName: typeof kscreenlocker_userName !== "undefined" ? kscreenlocker_userName : ""
                            clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                            clSurfaceContainerHighest: lockScreenUi.clSurfaceContainerHighest
                        }

                        GreetingPill {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.bottomMargin: landscapeContent.centerItemMargin
                            centerScale: lockScreenUi.centerScale
                            centerWidth: lockScreenUi.centerWidth
                            greetingInfo: lockScreenUi.greetingInfo
                            userName: typeof kscreenlocker_userName !== "undefined" ? kscreenlocker_userName : "User"
                            clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                            clPrimary: lockScreenUi.clPrimary
                        }

                        PasswordPill {
                            id: passwordPill

                            Layout.alignment: Qt.AlignHCenter
                            centerScale: lockScreenUi.centerScale
                            centerWidth: lockScreenUi.centerWidth
                            pillWidth: lockScreenUi.passwordPillWidth
                            focus: !lockScreenUi.isPortrait
                            outputVisible: lockScreenUi.showOnThisOutput
                            isAuthenticating: lockScreenUi.isAuthenticating
                            graceLocked: authHandler.graceLocked
                            lockoutActive: authHandler.lockoutActive
                            lockoutText: authHandler.lockoutText
                            hasFingerprint: lockScreenUi.hasFingerprint
                            fprintDisabledDueToTries: lockScreenUi.fprintDisabledDueToTries
                            hasFace: lockScreenUi.hasFace
                            faceActive: lockScreenUi.faceActive
                            faceDisabledDueToTries: lockScreenUi.faceDisabledDueToTries
                            clError: lockScreenUi.clError
                            clSurfaceContainer: lockScreenUi.clCardBg
                            clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                            clSurfaceFg: lockScreenUi.clSurfaceFg
                            clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                            clPrimary: lockScreenUi.clPrimary
                            clPrimaryFg: lockScreenUi.clPrimaryFg
                            onLoginRequested: pass => lockScreenUi.startLogin(pass)
                            onPasswordEdited: lockScreenUi.handlePasswordEdited()
                        }

                        Session {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: landscapeContent.centerItemMargin
                            centerScale: lockScreenUi.centerScale
                            isAuthenticating: lockScreenUi.isAuthenticating
                            clPrimary: lockScreenUi.clPrimary
                            clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                            sessionManagement: sessionManagement
                            customIcons: lockScreenUi.sessionIcons
                            showSleep: lockScreenUi.showSleep
                            showHibernate: lockScreenUi.showHibernate
                            showSwitchUser: lockScreenUi.showSwitchUser
                            showLogout: lockScreenUi.showLogout
                            showReboot: lockScreenUi.showReboot
                            showShutdown: lockScreenUi.showShutdown
                        }
                    }

                    Item {
                        id: landscapeStatusContainer

                        readonly property bool hasStatus: (capsLockState.locked && !lockScreenUi.authMessage) || Boolean(lockScreenUi.authMessage)

                        anchors.top: centerMainColumn.bottom
                        anchors.topMargin: landscapeContent.innerHeight >= 680 ? 6 : 2
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        height: hasStatus ? Math.max(14, statusCol.implicitHeight) : 0
                        visible: hasStatus

                        Column {
                            id: statusCol

                            anchors.top: parent.top
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: parent.width
                            spacing: 4 * lockScreenUi.centerScale

                            Text {
                                id: capsText

                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                visible: capsLockState.locked && !lockScreenUi.authMessage
                                text: i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Caps Lock is on")
                                font { pixelSize: LockScreenConfig.sizeSmall; family: LockScreenConfig.fontBody }
                                color: lockScreenUi.clSurfaceVariantFg
                                wrapMode: Text.WordWrap
                                opacity: visible ? 1 : 0

                                Behavior on opacity {
                                    NumberAnimation { duration: 300 }
                                }
                            }

                            Text {
                                id: errorText

                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                visible: false
                                text: lockScreenUi.authMessage
                                font { pixelSize: LockScreenConfig.sizeSmall; family: LockScreenConfig.fontBody }
                                color: lockScreenUi.clError
                                wrapMode: Text.WordWrap
                                scale: 0.7
                                opacity: 0
                            }

                        }
                    }
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignTop
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: landscapeContent.colSpacing

                    ResourcesCard {
                        id: resourcesCard
                        opacity: Math.pow(lockScreenUi.transitionSideOpacity, 0.9)
                        transform: Translate { x: 4 * lockScreenUi.transitionSideOffset; y: -2.4 * lockScreenUi.transitionSideOffset }

                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(landscapeContent.rightCardPool * 0.23)
                        implicitHeight: Layout.preferredHeight
                        cardRadius: lockScreenUi.cardRadius
                        centerScale: lockScreenUi.centerScale
                        liveCpu: lockScreenUi.liveCpu
                        liveTemp: lockScreenUi.liveTemp
                        liveRam: lockScreenUi.liveRam
                        liveDisk: lockScreenUi.liveDisk
                        cpuPercentage: Cpu.percentage ?? 0
                        memoryPercentage: Memory.percentage ?? 0
                        storagePercentage: Storage.percentage ?? 0
                        clSurface: lockScreenUi.clSurface
                        clSurfaceContainer: lockScreenUi.clCardBg
                        clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                        clSurfaceContainerHighest: lockScreenUi.clSurfaceContainerHighest
                        clPrimaryContainer: lockScreenUi.clPrimaryContainer
                        clSecondaryContainer: lockScreenUi.clSecondaryContainer
                        clTertiary: lockScreenUi.clTertiary
                        clOnTertiary: lockScreenUi.clOnTertiary
                        clOutline: lockScreenUi.clOutline
                        clSurfaceFg: lockScreenUi.clSurfaceFg
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        clPrimary: lockScreenUi.clPrimary
                        clSecondary: lockScreenUi.clSecondary
                        clError: lockScreenUi.clError
                    }

                    NotifDock {
                        opacity: Math.pow(lockScreenUi.transitionSideOpacity, 1.4)
                        transform: Translate { x: 4.5 * lockScreenUi.transitionSideOffset; y: 2.4 * lockScreenUi.transitionSideOffset }
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredHeight: Math.max(0, landscapeContent.rightCardPool - resourcesCard.Layout.preferredHeight)
                        cardRadius: lockScreenUi.cardRadius
                        centerScale: lockScreenUi.centerScale
                        liveNotifs: notifSync.items
                        isCaelestiaMode: lockScreenUi.isCaelestiaMode
                        hideNotifs: lockScreenUi.hideNotifs
                        clSurfaceContainer: lockScreenUi.clCardBg
                        clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                        clSurfaceContainerHighest: lockScreenUi.clSurfaceContainerHighest
                        clSecondaryContainer: lockScreenUi.clSecondaryContainer
                        clSurfaceFg: lockScreenUi.clSurfaceFg
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        clOutline: lockScreenUi.clOutline
                        onClearAllRequested: notifSync.clearAll()
                        onDndRequested: enabled => notifSync.setGameQuiet(enabled)
                    }
                }
            }
        }

        Item {
            id: portraitContent

            anchors.centerIn: parent
            width: Math.min(parent.width * 0.9, lockScreenUi.lockShort)
            height: portraitLayout.implicitHeight + 64 * lockScreenUi.centerScale
            visible: lockScreenUi.isPortrait
            clip: true

            Behavior on height {
                enabled: lockScreenUi.ready

                NumberAnimation { duration: 250; easing.type: Easing.OutCubic }
            }

            Item {
                anchors.fill: portraitBg
                layer.enabled: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle { width: portraitBg.width; height: portraitBg.height; radius: lockScreenUi.bgRadius }
                }

                ShaderEffectSource {
                    anchors.fill: parent
                    sourceItem: wallpaperBlur
                    sourceRect: Qt.rect(portraitContent.x, portraitContent.y, portraitContent.width, portraitContent.height)
                    live: true
                }

                Rectangle {
                    anchors.fill: parent
                    color: Qt.rgba(lockScreenUi.clSurface.r, lockScreenUi.clSurface.g, lockScreenUi.clSurface.b, 0.50)
                }
            }

            Rectangle {
                id: portraitBg

                anchors.fill: parent
                color: "transparent"
                border.color: Qt.rgba(lockScreenUi.clSurfaceVariantFg.r, lockScreenUi.clSurfaceVariantFg.g, lockScreenUi.clSurfaceVariantFg.b, 0.12)
                border.width: 1
                radius: lockScreenUi.bgRadius
            }

            ColumnLayout {
                id: portraitLayout

                anchors.centerIn: parent
                width: parent.width - 48 * lockScreenUi.centerScale
                spacing: 20 * lockScreenUi.centerScale
                opacity: lockScreenUi.transitionCenterOpacity
                transform: Scale {
                    origin.x: portraitLayout.width / 2
                    origin.y: portraitLayout.height / 2
                    xScale: lockScreenUi.transitionCenterScale
                    yScale: lockScreenUi.transitionCenterScale
                }

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    spacing: 24 * lockScreenUi.centerScale

                    ProfileAvatar {
                        Layout.preferredWidth: lockScreenUi.centerWidth * 0.4
                        Layout.preferredHeight: Layout.preferredWidth
                        centerScale: lockScreenUi.centerScale
                        profileShape: lockScreenUi.profilePicShape
                        rotateShape: lockScreenUi.rotateProfilePic
                        userImage: (typeof kscreenlocker_userImage !== "undefined" && kscreenlocker_userImage) ? kscreenlocker_userImage.toString() : ""
                        userName: typeof kscreenlocker_userName !== "undefined" ? kscreenlocker_userName : ""
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                        clSurfaceContainerHighest: lockScreenUi.clSurfaceContainerHighest
                    }

                    ClockWidget {
                        Layout.alignment: Qt.AlignVCenter | Qt.AlignHCenter
                        use12h: lockScreenUi.use12h
                        centerScale: lockScreenUi.centerScale
                        clPrimary: lockScreenUi.clPrimary
                        clSecondary: lockScreenUi.clSecondary
                        clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                        clSurfaceFg: lockScreenUi.clSurfaceFg
                        clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                    }
                }

                GreetingPill {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.bottomMargin: 8 * lockScreenUi.centerScale
                    centerScale: lockScreenUi.centerScale
                    centerWidth: lockScreenUi.centerWidth
                    greetingInfo: lockScreenUi.greetingInfo
                    userName: typeof kscreenlocker_userName !== "undefined" ? kscreenlocker_userName : "User"
                    pillColor: lockScreenUi.clCardBg
                    clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                    clPrimary: lockScreenUi.clPrimary
                }

                PasswordPill {
                    id: portraitPasswordPill

                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 8 * lockScreenUi.centerScale
                    Layout.bottomMargin: 8 * lockScreenUi.centerScale
                    centerScale: lockScreenUi.centerScale
                    centerWidth: lockScreenUi.centerWidth
                    pillWidth: lockScreenUi.passwordPillWidth
                    focus: lockScreenUi.isPortrait
                    outputVisible: lockScreenUi.showOnThisOutput
                    isAuthenticating: lockScreenUi.isAuthenticating
                    graceLocked: authHandler.graceLocked
                    lockoutActive: authHandler.lockoutActive
                    lockoutText: authHandler.lockoutText
                    hasFingerprint: lockScreenUi.hasFingerprint
                    fprintDisabledDueToTries: lockScreenUi.fprintDisabledDueToTries
                    hasFace: lockScreenUi.hasFace
                    faceActive: lockScreenUi.faceActive
                    faceDisabledDueToTries: lockScreenUi.faceDisabledDueToTries
                    clError: lockScreenUi.clError
                    clSurfaceContainer: lockScreenUi.clCardBg
                    clSurfaceContainerHigh: lockScreenUi.clCardBgHigh
                    clSurfaceFg: lockScreenUi.clSurfaceFg
                    clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                    clPrimary: lockScreenUi.clPrimary
                    clPrimaryFg: lockScreenUi.clPrimaryFg
                    onLoginRequested: pass => lockScreenUi.startLogin(pass)
                    onPasswordEdited: lockScreenUi.handlePasswordEdited()
                }

                Session {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 4 * lockScreenUi.centerScale
                    Layout.bottomMargin: 4 * lockScreenUi.centerScale
                    centerScale: lockScreenUi.centerScale
                    isAuthenticating: lockScreenUi.isAuthenticating
                    clPrimary: lockScreenUi.clPrimary
                    clSurfaceVariantFg: lockScreenUi.clSurfaceVariantFg
                    sessionManagement: sessionManagement
                    customIcons: lockScreenUi.sessionIcons
                    showSleep: lockScreenUi.showSleep
                    showHibernate: lockScreenUi.showHibernate
                    showSwitchUser: lockScreenUi.showSwitchUser
                    showLogout: lockScreenUi.showLogout
                    showReboot: lockScreenUi.showReboot
                    showShutdown: lockScreenUi.showShutdown
                }

                Item {
                    id: portraitStatusContainer

                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: true
                    Layout.preferredHeight: 64 * lockScreenUi.centerScale
                    implicitHeight: Layout.preferredHeight
                    Layout.topMargin: 4 * lockScreenUi.centerScale
                    Layout.bottomMargin: 8 * lockScreenUi.centerScale

                    Column {
                        anchors.top: parent.top
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        spacing: 4 * lockScreenUi.centerScale

                        Text {
                            id: portraitCapsText

                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            visible: capsLockState.locked && !lockScreenUi.authMessage
                            text: i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:status", "Caps Lock is on")
                            font { pixelSize: LockScreenConfig.sizeSmall; family: LockScreenConfig.fontBody }
                            color: lockScreenUi.clSurfaceVariantFg
                            wrapMode: Text.WordWrap
                            opacity: visible ? 1 : 0

                            Behavior on opacity {
                                NumberAnimation { duration: 300 }
                            }
                        }

                        Text {
                            id: portraitErrorText

                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            visible: false
                            text: lockScreenUi.authMessage
                            font { pixelSize: LockScreenConfig.sizeSmall; family: LockScreenConfig.fontBody }
                            color: lockScreenUi.clError
                            wrapMode: Text.WordWrap
                            scale: 0.7
                            opacity: 0
                        }

                    }
                }
            }

            RowLayout {
                anchors { bottom: parent.bottom; left: parent.left; right: parent.right; margins: Kirigami.Units.smallSpacing }
                spacing: Kirigami.Units.smallSpacing

                PlasmaComponents3.ToolButton {
                    icon.name: "input-keyboard"
                    text: kls.layoutNames.longName
                    visible: kls.hasMultipleKeyboardLayouts
                    Layout.fillHeight: true
                    onClicked: kls.keyboardLayout.switchToNextLayout()

                    PW.KeyboardLayoutSwitcher {
                        id: kls

                        anchors.fill: parent
                        acceptedButtons: Qt.NoButton
                    }
                }

                Item {
                    Layout.fillWidth: true
                }
            }
        }
    }
}
