#pragma once

#include <qcolor.h>
#include <qstring.h>
#include <qstringlist.h>

namespace caelestia::services {

/// Owns the files and configuration keys behind the KDE-Rounded-Corners effect,
/// without touching KWin itself.
class WindowRoundingConfig {
public:
    static constexpr int kMaxRadius = 100;

    [[nodiscard]] static QStringList effectPluginDirs();
    [[nodiscard]] static bool pluginInstalled();

    static bool writeEffectConfig(bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline);
    static bool setPluginEnabled(bool enabled);

    [[nodiscard]] static QColor normalizedOutline(const QColor& color);

    [[nodiscard]] static QString darklyStatePath();
    [[nodiscard]] static bool darklyStateExists();
    [[nodiscard]] static bool saveDarklyOriginal(bool original);
    [[nodiscard]] static bool readDarklyRoundedCorners();
    [[nodiscard]] static bool writeDarklyRoundedCorners(bool rounded);
    [[nodiscard]] static bool disableDarklyRounding();
    [[nodiscard]] static bool restoreDarklyRoundedCorners();
};

} // namespace caelestia::services
