#pragma once

#include "../Settings/objectnode.hpp"
#include "common.hpp"
#include "enums.hpp"

namespace caelestia::config {

class TabSwitchConfig : public settings::ObjectNode {
    CONFIG_NODE(TabSwitchConfig, settings::ObjectNode)

    CONFIG_PROPERTY(bool, enabled, true)
    CONFIG_PROPERTY(bool, currentDesktopOnly, false)
    CONFIG_PROPERTY(bool, previewOnDesktop, true)
    CONFIG_PROPERTY(bool, showMinimized, true)
    CONFIG_PROPERTY(bool, allScreens, true)
    CONFIG_ENUM_PROPERTY(TabSwitchLayout, layout, TabSwitchLayout::Caelestia)
    CONFIG_PROPERTY(bool, activateOnRelease, true)
    CONFIG_PROPERTY(bool, startOnSecond, true)
    CONFIG_PROPERTY(int, revealDelay, 0)
    CONFIG_PROPERTY(bool, hoverSelect, false)
    CONFIG_PROPERTY(bool, searchEnabled, true)
    CONFIG_PROPERTY(bool, searchOnOpen, false)
    CONFIG_PROPERTY(bool, vimNavigation, false)
    CONFIG_PROPERTY(bool, groupByApp, false)
    CONFIG_PROPERTY(QString, order, u"recent"_s)
    CONFIG_PROPERTY(bool, minimizedLast, false)
    CONFIG_PROPERTY(bool, showFullscreen, true)
    CONFIG_PROPERTY(QStringList, excludedApps, {})
    CONFIG_PROPERTY(QString, placement, u"pointer"_s)
    CONFIG_PROPERTY(QString, outputName, {})
    CONFIG_PROPERTY(bool, centered, true)
    CONFIG_PROPERTY(bool, livePreviews, true)
    CONFIG_PROPERTY(int, previewScale, 100)
    CONFIG_PROPERTY(int, gridColumns, 0)
    CONFIG_PROPERTY(QString, titleVisibility, u"layout"_s)
    CONFIG_PROPERTY(bool, showAppName, false)
    CONFIG_PROPERTY(QString, controlsVisibility, u"hover"_s)
};

} // namespace caelestia::config
