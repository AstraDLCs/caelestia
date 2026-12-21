#pragma once

#include <qcolor.h>
#include <qstring.h>
#include <qstringlist.h>
#include <qvariant.h>

namespace caelestia::services {

struct WindowRoundingOptions {
    bool roundMaximize = true;
    bool outlineMaximize = false;
    bool roundTile = true;
    bool outlineTile = true;
    bool roundFullScreen = false;
    bool outlineFullScreen = false;
    bool nativeShadows = true;
    double outlineThickness = 1.0;
    double inactiveOutlineThickness = 1.0;
    int activeOutlineAlpha = 255;
    int inactiveOutlineAlpha = 255;

    bool operator==(const WindowRoundingOptions&) const = default;
};

/// Owns the files and configuration keys behind the KDE-Rounded-Corners effect,
/// without touching KWin itself.
class WindowRoundingConfig {
public:
    static constexpr int kMaxRadius = 100;
    static constexpr double kMaxOutlineThickness = 10.0;

    [[nodiscard]] static QStringList effectPluginDirs();
    [[nodiscard]] static bool pluginInstalled();
    [[nodiscard]] static WindowRoundingOptions parseOptions(const QVariantMap& map);

    static bool writeEffectConfig(bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline,
        const WindowRoundingOptions& options = {});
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
