#pragma once

#include <qstring.h>
#include <qstringlist.h>

#include "../Settings/objectnode.hpp"
#include "common.hpp"

namespace caelestia::config {

class FocusSchedule : public settings::ObjectNode {
    CONFIG_NODE(FocusSchedule, settings::ObjectNode)

    CONFIG_PROPERTY(QString, name, {})
    CONFIG_PROPERTY(QStringList, days, {})
    CONFIG_PROPERTY(QString, start, QStringLiteral("09:00"))
    CONFIG_PROPERTY(QString, end, QStringLiteral("17:00"))
};
CONFIG_LIST_TYPE(FocusSchedule, FocusScheduleList)

class NotifsConfig : public settings::ObjectNode {
    CONFIG_NODE(NotifsConfig, settings::ObjectNode)

    CONFIG_GLOBAL_PROPERTY(bool, expire, true)
    CONFIG_GLOBAL_PROPERTY(QString, fullscreen, QStringLiteral("off"))
    CONFIG_GLOBAL_PROPERTY(QString, monitor, QStringLiteral("all"))
    CONFIG_GLOBAL_PROPERTY(int, defaultExpireTimeout, 5000)
    CONFIG_GLOBAL_PROPERTY(int, fullscreenExpireTimeout, 2000)
    CONFIG_PROPERTY(qreal, clearThreshold, 0.3)
    CONFIG_PROPERTY(int, expandThreshold, 20)
    CONFIG_GLOBAL_PROPERTY(bool, actionOnClick, true)
    CONFIG_PROPERTY(int, groupPreviewNum, 3)
    CONFIG_PROPERTY(bool, openExpanded, false)
    CONFIG_GLOBAL_PROPERTY(QString, position, QStringLiteral("auto"))
    CONFIG_GLOBAL_PROPERTY(int, maxPopups, 8)
    CONFIG_GLOBAL_PROPERTY(int, maxNotifs, 50)

    CONFIG_GLOBAL_PROPERTY(bool, focusEnabled, false)
    CONFIG_GLOBAL_PROPERTY(bool, focusCalendar, false)
    CONFIG_GLOBAL_LIST(FocusScheduleList, focusSchedules, {})
    CONFIG_GLOBAL_PROPERTY(QStringList, focusAllowlist, QStringList())

    CONFIG_GLOBAL_PROPERTY(QStringList, mutedApps, QStringList())
};

} // namespace caelestia::config
