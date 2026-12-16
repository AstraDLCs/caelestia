pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    enum Type {
        Filled,
        Tonal
    }

    property real horizontalPadding: Tokens.padding.medium
    property real verticalPadding: Tokens.padding.small
    property int type: SplitButton.Filled
    property bool disabled
    property var menuOnTop: undefined
    readonly property bool isMenuOnTop: {
        if (root.menuOnTop !== undefined)
            return Boolean(root.menuOnTop);
        return menu.flippedY;
    }
    property string fallbackIcon
    property string fallbackText
    property real minLeftWidth
    readonly property string preview: root.active?.preview ?? ""

    property alias menuItems: menu.items
    property alias active: menu.active
    property alias recommended: menu.recommended
    property alias expanded: menu.expanded
    readonly property alias menu: menu
    readonly property alias iconLabel: leadingIcon.iconLabel
    readonly property alias label: label
    readonly property alias stateLayer: stateLayer
    readonly property alias textRow: textRow
    readonly property alias expandBtn: expandBtn

    // A split button can carry custom content instead of the icon/label pair, put its
    // expand segment first, and drive that segment without a popup menu: a toolbar
    // capsule can then use the same component the settings use.
    property bool expandFirst: false
    property bool vertical: false
    property bool showLeft: true
    property bool showExpand: true
    property bool leftInteractive: true
    property bool customExpand: false
    property bool expandOpen: false
    property bool expandHover: true
    property bool centerExpandIcon: false
    property int expandButtons: Qt.LeftButton
    property string expandIconName: "expand_more"
    property Component expandContent: null
    property real expandIconAngle: NaN
    property var expandIconFontStyle: Tokens.font.icon.small
    property real buttonHeight: 0
    readonly property real outerRadius: expandBtn.implicitHeight / 2 * Math.min(1, Tokens.rounding.scale)
    readonly property real innerRadius: Tokens.rounding.medium / 2
    readonly property bool expandState: root.customExpand ? root.expandOpen : root.expanded
    readonly property bool innerTL: root.showExpand && root.expandFirst
    readonly property bool innerTR: root.showExpand && (root.vertical ? root.expandFirst : !root.expandFirst)
    readonly property bool innerBL: root.showExpand && (root.vertical ? !root.expandFirst : root.expandFirst)
    readonly property bool innerBR: root.showExpand && !root.expandFirst
    default property alias contentData: customContent.data
    readonly property bool hasCustomContent: customContent.children.length > 0

    property color colour: type == SplitButton.Filled ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer
    property color leftColour: root.colour
    property color expandColour: root.colour
    property color textColour: type == SplitButton.Filled ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer

    property real spacing: Math.floor(Tokens.spacing.extraSmall / 2)

    signal expandClicked(int button)

    implicitWidth: root.vertical ? Math.max(root.showLeft ? leftButton.width : 0, root.showExpand ? expandBtn.width : 0) : (root.showLeft ? leftButton.width : 0) + (root.showLeft && root.showExpand ? root.spacing : 0) + (root.showExpand ? expandBtn.width : 0)
    implicitHeight: root.vertical ? (root.showLeft ? leftButton.height : 0) + (root.showLeft && root.showExpand ? root.spacing : 0) + (root.showExpand ? expandBtn.height : 0) : Math.max(root.showLeft ? leftButton.height : 0, root.showExpand ? expandBtn.height : 0)

    StyledRect {
        id: leftButton

        visible: root.showLeft
        x: root.vertical ? 0 : root.expandFirst ? (root.showExpand ? expandBtn.width + root.spacing : 0) : 0
        y: root.vertical ? root.expandFirst ? (root.showExpand ? expandBtn.height + root.spacing : 0) : 0 : 0
        width: implicitWidth
        height: implicitHeight
        implicitWidth: root.vertical ? (root.buttonHeight > 0 ? root.buttonHeight : expandBtn.implicitWidth) : Math.max(root.minLeftWidth, (root.hasCustomContent ? customContent.implicitWidth : textRow.implicitWidth) + root.horizontalPadding * 2)
        implicitHeight: root.vertical ? (root.hasCustomContent ? customContent.implicitHeight : textRow.implicitHeight) + root.horizontalPadding * 2 : root.buttonHeight > 0 ? root.buttonHeight : expandBtn.implicitHeight
        radius: root.outerRadius
        topLeftRadius: root.innerTL ? root.innerRadius : root.outerRadius
        bottomLeftRadius: root.innerBL ? root.innerRadius : root.outerRadius
        topRightRadius: root.innerTR ? root.innerRadius : root.outerRadius
        bottomRightRadius: root.innerBR ? root.innerRadius : root.outerRadius
        color: root.disabled ? Colours.disabledContainer : root.leftColour

        StateLayer {
            id: stateLayer

            topLeftRadius: parent.topLeftRadius
            topRightRadius: parent.topRightRadius
            bottomLeftRadius: parent.bottomLeftRadius
            bottomRightRadius: parent.bottomRightRadius
            color: root.textColour
            disabled: root.disabled || !root.leftInteractive
            onClicked: root.active?.clicked()
        }

        RowLayout {
            id: textRow

            anchors.centerIn: parent
            anchors.horizontalCenterOffset: Math.floor(root.verticalPadding / 4)
            visible: !root.hasCustomContent
            spacing: Tokens.spacing.small

            MenuLeadingIcon {
                id: leadingIcon

                preview: root.preview
                previewSize: leadingIcon.iconLabel.implicitHeight
                animate: true
                icon: root.active?.activeIcon ?? root.fallbackIcon
                color: root.disabled ? Colours.disabledContent : root.textColour
                fill: 1
            }

            StyledText {
                id: label

                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: implicitWidth
                animate: true
                text: root.active?.activeText ?? root.fallbackText
                color: root.disabled ? Colours.disabledContent : root.textColour
                clip: true

                Behavior on Layout.preferredWidth {
                    Anim {
                        type: Anim.Emphasized
                    }
                }
            }
        }

        Item {
            id: customContent

            anchors.centerIn: parent
            visible: root.hasCustomContent
            implicitWidth: childrenRect.width
            implicitHeight: childrenRect.height
        }
    }

    StyledRect {
        id: expandBtn

        property real rad: root.expandState ? root.outerRadius : root.innerRadius

        visible: root.showExpand
        x: root.vertical ? 0 : root.expandFirst ? 0 : (root.showLeft ? leftButton.width + root.spacing : 0)
        y: root.vertical ? root.expandFirst ? 0 : (root.showLeft ? leftButton.height + root.spacing : 0) : 0
        width: implicitWidth
        height: implicitHeight
        implicitWidth: implicitHeight
        implicitHeight: root.buttonHeight > 0 ? root.buttonHeight : expandIcon.implicitHeight + root.verticalPadding * 2
        radius: root.outerRadius
        topLeftRadius: root.showLeft && !root.expandFirst ? rad : root.outerRadius
        bottomLeftRadius: root.showLeft && (root.vertical ? root.expandFirst : !root.expandFirst) ? rad : root.outerRadius
        topRightRadius: root.showLeft && (root.vertical ? !root.expandFirst : root.expandFirst) ? rad : root.outerRadius
        bottomRightRadius: root.showLeft && root.expandFirst ? rad : root.outerRadius
        color: root.disabled ? Colours.disabledContainer : root.expandColour

        Behavior on rad {
            Anim {}
        }

        StateLayer {
            id: expandStateLayer

            rect.topLeftRadius: parent.topLeftRadius
            rect.topRightRadius: parent.topRightRadius
            rect.bottomLeftRadius: parent.bottomLeftRadius
            rect.bottomRightRadius: parent.bottomRightRadius
            color: root.textColour
            disabled: root.disabled
            showHoverBackground: root.expandHover
            acceptedButtons: root.expandButtons
            onClicked: mouse => {
                if (root.customExpand)
                    root.expandClicked(mouse.button);
                else
                    root.expanded = !root.expanded;
            }
        }

        Loader {
            anchors.centerIn: parent
            active: root.expandContent !== null
            sourceComponent: root.expandContent
            visible: active
        }

        MaterialIcon {
            id: expandIcon

            anchors.centerIn: parent
            visible: root.expandContent === null
            anchors.horizontalCenterOffset: root.centerExpandIcon ? 0 : root.expandState ? 0 : -Math.floor(root.verticalPadding / 4)

            text: root.expandIconName
            fontStyle: root.expandIconFontStyle
            color: root.disabled ? Colours.disabledContent : root.textColour
            rotation: isNaN(root.expandIconAngle) ? root.expandState ? 180 : 0 : root.expandIconAngle

            Behavior on anchors.horizontalCenterOffset {
                Anim {}
            }

            Behavior on rotation {
                Anim {}
            }
        }
    }

    Menu {
        id: menu

        attachTo: expandBtn
        autoFlipY: root.menuOnTop === undefined
        attachSideY: root.isMenuOnTop ? Menu.Top : Menu.Bottom
        thisSideY: root.isMenuOnTop ? Menu.Bottom : Menu.Top
        marginY: Tokens.spacing.small * (root.isMenuOnTop ? -1 : 1)
    }
}
