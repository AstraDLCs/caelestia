pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

PageBase {
    id: root

    property string customWallpaperPath: ""

    readonly property bool faceAuthAvailable: FaceAuthSetup.state === FaceAuthSetup.State.Unknown || FaceAuthSetup.providerAvailable

    readonly property list<MenuItem> fprintTriesItems: [
        MenuItem {
            property int value: 1

            text: qsTr("1 attempt")
        },
        MenuItem {
            property int value: 2

            text: qsTr("2 attempts")
        },
        MenuItem {
            property int value: 3

            text: qsTr("3 attempts")
        },
        MenuItem {
            property int value: 4

            text: qsTr("4 attempts")
        },
        MenuItem {
            property int value: 5

            text: qsTr("5 attempts")
        }
    ]

    readonly property list<MenuItem> faceProviderItems: [
        MenuItem {
            property int value: FaceAuthProvider.Howdy

            text: "Howdy"
        },
        MenuItem {
            property int value: FaceAuthProvider.Visage

            text: "Visage"
        }
    ]

    readonly property list<MenuItem> lockShapeItems: [
        MenuItem {
            property int value: -1

            text: qsTr("Random")
        },
        MenuItem {
            property int value: MaterialShape.Circle

            text: qsTr("Circle")
        },
        MenuItem {
            property int value: MaterialShape.Square

            text: qsTr("Square")
        },
        MenuItem {
            property int value: MaterialShape.Pill

            text: qsTr("Pill")
        },
        MenuItem {
            property int value: MaterialShape.Diamond

            text: qsTr("Diamond")
        },
        MenuItem {
            property int value: MaterialShape.ClamShell

            text: qsTr("Clam Shell")
        },
        MenuItem {
            property int value: MaterialShape.Pentagon

            text: qsTr("Pentagon")
        },
        MenuItem {
            property int value: MaterialShape.Gem

            text: qsTr("Gem")
        },
        MenuItem {
            property int value: MaterialShape.Cookie4Sided

            text: qsTr("Cookie 4-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie6Sided

            text: qsTr("Cookie 6-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie7Sided

            text: qsTr("Cookie 7-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie9Sided

            text: qsTr("Cookie 9-Sided")
        },
        MenuItem {
            property int value: MaterialShape.Cookie12Sided

            text: qsTr("Cookie 12-Sided")
        }
    ]

    function syncFaceAuth(enabled: bool): void {
        if (!enabled) {
            Quickshell.execDetached([
                "kwriteconfig6", "--file", "kscreenlockerrc",
                "--group", "Authenticators", "--key", "Face", "false"
            ]);
            return;
        }
        FaceAuthSetup.sync(GlobalConfig.lock.faceAuthProvider === FaceAuthProvider.Visage ? "visage" : "howdy");
    }

    function syncFaceProvider(): void {
        if (GlobalConfig.lock.enableFaceAuth)
            syncFaceAuth(true);
    }

    Component.onCompleted: {
        FaceAuthSetup.provider = GlobalConfig.lock.faceAuthProvider === FaceAuthProvider.Visage ? "visage" : "howdy";
        if (PrivilegedHelpers.resolved)
            FaceAuthSetup.check(FaceAuthSetup.provider);
    }

    isSubPage: true
    title: qsTr("Lock Screen")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        Process {
            id: readWallpaperProc

            running: true
            command: ["kreadconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--group", "Wallpaper", "--group", "org.kde.image", "--group", "General", "--key", "Image"]
            stdout: SplitParser {
                onRead: data => {
                    var p = data.trim();
                    if (p.startsWith("file://"))
                        p = p.slice(7);
                    root.customWallpaperPath = p;
                }
            }
        }

        SettingsSection {
            title: qsTr("Wallpaper")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Sync with desktop wallpaper")
                subtext: qsTr("Keep the lock screen wallpaper in sync with the desktop wallpaper")
                reset: ({ node: GlobalConfig.lock, setting: "syncWallpaper" })
                checked: GlobalConfig.lock.syncWallpaper
                onToggled: {
                    GlobalConfig.lock.syncWallpaper = checked;
                    GlobalConfig.save();
                    if (checked && Wallpapers.current && !Images.isVideo(Wallpapers.current))
                        Wallpapers.syncPlasmaWallpaper(Wallpapers.current);
                    else if (!checked)
                        readWallpaperProc.running = true;
                }
            }

            NavRow {
                visible: !GlobalConfig.lock.syncWallpaper
                Layout.fillWidth: true
                icon: "image"
                label: qsTr("Lock screen wallpaper")
                status: root.customWallpaperPath ? root.customWallpaperPath.split("/").pop() : qsTr("Select an image...")
                onClicked: browseDialog.open()

                FileDialog {
                    id: browseDialog

                    title: qsTr("Lock screen wallpaper")
                    filterLabel: qsTr("Image files")
                    filters: Images.validImageExtensions
                    onAccepted: path => {
                        root.customWallpaperPath = path;
                        Quickshell.execDetached(["kwriteconfig6", "--file", "kscreenlockerrc", "--group", "Greeter", "--group", "Wallpaper", "--group", "org.kde.image", "--group", "General", "--key", "Image", "file://" + path]);
                    }
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Blur wallpaper")
                subtext: qsTr("Blur the whole wallpaper instead of only the area behind the widgets")
                reset: ({ node: GlobalConfig.lock, setting: "blurWallpaper" })
                checked: GlobalConfig.lock.blurWallpaper
                onToggled: {
                    GlobalConfig.lock.blurWallpaper = checked;
                    GlobalConfig.save();
                }
            }
        }

        SettingsSection {
            title: qsTr("Authentication")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Fingerprint unlock")
                subtext: qsTr("Allow fingerprint authentication on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "enableFprint" })
                checked: GlobalConfig.lock.enableFprint
                onToggled: {
                    GlobalConfig.lock.enableFprint = checked;
                    GlobalConfig.save();
                }
            }

            SelectRow {
                Layout.fillWidth: true
                label: qsTr("Fingerprint attempts")
                subtext: qsTr("Tries before falling back to password")
                active: {
                    for (let i = 0; i < fprintTriesItems.length; i++) {
                        if (fprintTriesItems[i].value === GlobalConfig.lock.maxFprintTries)
                            return fprintTriesItems[i];
                    }
                    return fprintTriesItems[2];
                }
                menuItems: fprintTriesItems
                onSelected: item => {
                    GlobalConfig.lock.maxFprintTries = item.value;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Face unlock")
                subtext: root.faceAuthAvailable ? qsTr("Allow face authentication on the lock screen") : qsTr("Install %1 to enable face unlock").arg(FaceAuthSetup.providerLabel)
                enabled: root.faceAuthAvailable || GlobalConfig.lock.enableFaceAuth
                opacity: enabled ? 1 : 0.5
                reset: ({ node: GlobalConfig.lock, setting: "enableFaceAuth" })
                checked: GlobalConfig.lock.enableFaceAuth
                onToggled: {
                    GlobalConfig.lock.enableFaceAuth = checked;
                    GlobalConfig.save();
                    root.syncFaceAuth(checked);
                }
            }

            SelectRow {
                visible: GlobalConfig.lock.enableFaceAuth
                Layout.fillWidth: true
                label: qsTr("Face authentication provider")
                subtext: qsTr("Which face recognition tool to use")
                active: {
                    for (let i = 0; i < faceProviderItems.length; i++) {
                        if (faceProviderItems[i].value === GlobalConfig.lock.faceAuthProvider)
                            return faceProviderItems[i];
                    }
                    return faceProviderItems[0];
                }
                menuItems: faceProviderItems
                onSelected: item => {
                    GlobalConfig.lock.faceAuthProvider = item.value;
                    GlobalConfig.save();
                    root.syncFaceProvider();
                }
            }

            SelectRow {
                visible: GlobalConfig.lock.enableFaceAuth
                Layout.fillWidth: true
                label: qsTr("Face authentication attempts")
                subtext: qsTr("Tries before falling back to password")
                active: {
                    for (let i = 0; i < fprintTriesItems.length; i++) {
                        if (fprintTriesItems[i].value === GlobalConfig.lock.maxFaceAuthTries)
                            return fprintTriesItems[i];
                    }
                    return fprintTriesItems[2];
                }
                menuItems: fprintTriesItems
                onSelected: item => {
                    GlobalConfig.lock.maxFaceAuthTries = item.value;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                visible: GlobalConfig.lock.enableFaceAuth
                Layout.fillWidth: true
                text: qsTr("Face unlock on wake")
                subtext: qsTr("Start face authentication after resuming from sleep")
                reset: ({ node: GlobalConfig.lock, setting: "triggerFaceAuthOnWake" })
                checked: GlobalConfig.lock.triggerFaceAuthOnWake
                onToggled: {
                    GlobalConfig.lock.triggerFaceAuthOnWake = checked;
                    GlobalConfig.save();
                }
            }

            RowButton {
                icon: "face"
                text: qsTr("Face authentication setup")
                subtext: FaceAuthSetup.status
                trailingIcon: "chevron_right"
                enabled: !FaceAuthSetup.busy
                onClicked: FaceAuthSetup.run()
            }
        }

        SettingsSection {
            title: qsTr("General")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Lock screen transitions")
                subtext: qsTr("Animate when locking and unlocking")
                reset: ({ node: GlobalConfig.lock, setting: "animateTransitions" })
                checked: GlobalConfig.lock.animateTransitions
                onToggled: {
                    GlobalConfig.lock.animateTransitions = checked;
                    GlobalConfig.save();
                }
            }

            SelectRow {
                Layout.fillWidth: true
                label: qsTr("Profile picture shape")
                subtext: qsTr("Choose the shape of the profile picture on the lock screen")
                fallbackIcon: "person"
                fallbackText: qsTr("Pentagon")
                active: {
                    for (let i = 0; i < lockShapeItems.length; i++) {
                        if (lockShapeItems[i].value === GlobalConfig.lock.profilePicShape)
                            return lockShapeItems[i];
                    }
                    return lockShapeItems[0];
                }
                menuItems: lockShapeItems
                onSelected: item => {
                    GlobalConfig.lock.profilePicShape = item.value;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Rotate profile picture shape")
                subtext: qsTr("Continuously rotate the profile picture shape")
                reset: ({ node: GlobalConfig.lock, setting: "rotateProfilePic" })
                checked: GlobalConfig.lock.rotateProfilePic
                onToggled: {
                    GlobalConfig.lock.rotateProfilePic = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Lock on startup")
                subtext: qsTr("Lock the session shortly after logging in")
                reset: ({ node: GlobalConfig.lock, setting: "lockOnStartup" })
                checked: GlobalConfig.lock.lockOnStartup
                onToggled: {
                    GlobalConfig.lock.lockOnStartup = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Hide notifications")
                subtext: qsTr("Hide notification previews until you unlock")
                reset: ({ node: GlobalConfig.lock, setting: "hideNotifs" })
                checked: GlobalConfig.lock.hideNotifs
                onToggled: {
                    GlobalConfig.lock.hideNotifs = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Recolor logo")
                subtext: qsTr("Tint the lock screen artwork to match the palette")
                reset: ({ node: GlobalConfig.lock, setting: "recolourLogo" })
                checked: GlobalConfig.lock.recolourLogo
                onToggled: {
                    GlobalConfig.lock.recolourLogo = checked;
                    GlobalConfig.save();
                }
            }
        }

        SettingsSection {
            title: qsTr("Session icons")

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Sleep")
                subtext: qsTr("Show sleep action on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "showSleep" })
                checked: GlobalConfig.lock.showSleep
                onToggled: {
                    GlobalConfig.lock.showSleep = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Hibernate")
                subtext: qsTr("Show hibernate action on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "showHibernate" })
                checked: GlobalConfig.lock.showHibernate
                onToggled: {
                    GlobalConfig.lock.showHibernate = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Switch user")
                subtext: qsTr("Show switch user action on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "showSwitchUser" })
                checked: GlobalConfig.lock.showSwitchUser
                onToggled: {
                    GlobalConfig.lock.showSwitchUser = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Log out")
                subtext: qsTr("Show log out action on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "showLogout" })
                checked: GlobalConfig.lock.showLogout
                onToggled: {
                    GlobalConfig.lock.showLogout = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Restart")
                subtext: qsTr("Show restart action on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "showReboot" })
                checked: GlobalConfig.lock.showReboot
                onToggled: {
                    GlobalConfig.lock.showReboot = checked;
                    GlobalConfig.save();
                }
            }

            ToggleRow {
                Layout.fillWidth: true
                text: qsTr("Shut down")
                subtext: qsTr("Show shut down action on the lock screen")
                reset: ({ node: GlobalConfig.lock, setting: "showShutdown" })
                checked: GlobalConfig.lock.showShutdown
                onToggled: {
                    GlobalConfig.lock.showShutdown = checked;
                    GlobalConfig.save();
                }
            }
        }
    }
}
