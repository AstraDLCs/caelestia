#include "windowroundingbridge.hpp"

#include <KConfig>
#include <KConfigGroup>
#include <KSharedConfig>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QtMath>

namespace caelestia::services {

namespace {

constexpr auto kEffectName = "kwin4_effect_shapecorners";
constexpr auto kEffectPluginFile = "kwin4_effect_shapecorners.so";
constexpr int kMaxRadius = 100;

const QStringList& effectPluginDirs() {
    static const QStringList dirs = {
        QStringLiteral("/usr/lib/qt6/plugins/kwin/effects/plugins"),
        QStringLiteral("/usr/lib64/qt6/plugins/kwin/effects/plugins"),
        QStringLiteral("/usr/local/lib/qt6/plugins/kwin/effects/plugins"),
        QStringLiteral("/usr/local/lib64/qt6/plugins/kwin/effects/plugins"),
    };
    return dirs;
}

QString darklyStatePath() {
    QString state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty())
        state = QDir::homePath() + QStringLiteral("/.local/state");
    return state + QStringLiteral("/caelestia/window-rounding-darkly");
}

void syncConfig(const KSharedConfig::Ptr& config) {
#if KCONFIG_VERSION_MAJOR > 6 || (KCONFIG_VERSION_MAJOR == 6 && KCONFIG_VERSION_MINOR >= 33)
    config->syncNow();
#else
    config->sync();
#endif
}

bool pluginInstalled() {
    for (const QString& dir : effectPluginDirs()) {
        if (QFileInfo::exists(dir + QLatin1Char('/') + QLatin1String(kEffectPluginFile)))
            return true;
    }
    return false;
}

} // namespace

WindowRoundingBridge::WindowRoundingBridge(QObject* parent)
    : QObject(parent)
    , m_available(pluginInstalled()) {}

bool WindowRoundingBridge::available() const {
    return m_available;
}

void WindowRoundingBridge::refresh() {
    const bool nowAvailable = pluginInstalled();
    if (nowAvailable != m_available) {
        m_available = nowAvailable;
        emit availabilityChanged();
    }

    if (m_available)
        setLoaded(kwinEffectLoaded());
    else
        setLoaded(false);
}

void WindowRoundingBridge::setLoaded(bool loaded) {
    if (m_loaded == loaded)
        return;
    m_loaded = loaded;
    emit loadedChanged();
}

bool WindowRoundingBridge::writeConfig(
    bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline) {
    const int clamped = qBound(0, radius, kMaxRadius);
    auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
    config->reparseConfiguration();

    KConfigGroup plugins = config->group(QStringLiteral("Plugins"));
    KConfigGroup rc = config->group(QStringLiteral("Round-Corners"));
    bool changed = false;

    const auto setBool = [&changed](KConfigGroup& group, const QString& key, bool value) {
        if (group.readEntry(key, !value) == value)
            return;
        group.writeEntry(key, value);
        changed = true;
    };
    const auto setInt = [&changed](KConfigGroup& group, const QString& key, int value) {
        if (group.readEntry(key, -1) == value)
            return;
        group.writeEntry(key, value);
        changed = true;
    };
    const auto setDouble = [&changed](KConfigGroup& group, const QString& key, double value) {
        if (qAbs(group.readEntry(key, -1.0) - value) < 0.0001)
            return;
        group.writeEntry(key, value);
        changed = true;
    };
    const auto setColor = [&changed](KConfigGroup& group, const QString& key, QColor value) {
        value = value.toRgb();
        value.setAlpha(255);
        const QColor current = group.readEntry(key, QColor());
        if (current.isValid() && current.rgb() == value.rgb())
            return;
        group.writeEntry(key, value);
        changed = true;
    };

    setBool(plugins, QStringLiteral("kwin4_effect_shapecornersEnabled"), enabled);

    setInt(rc, QStringLiteral("Size"), clamped);
    setInt(rc, QStringLiteral("InactiveCornerRadius"), clamped);

    // Keep maximized and tiled windows rounded, but leave fullscreen windows square.
    setBool(rc, QStringLiteral("DisableRoundMaximize"), false);
    setBool(rc, QStringLiteral("DisableOutlineMaximize"), false);
    setBool(rc, QStringLiteral("DisableRoundTile"), false);
    setBool(rc, QStringLiteral("DisableOutlineTile"), false);
    setBool(rc, QStringLiteral("DisableRoundFullScreen"), true);
    setBool(rc, QStringLiteral("DisableOutlineFullScreen"), true);

    setBool(rc, QStringLiteral("UseNativeDecorationShadows"), true);

    setBool(rc, QStringLiteral("ActiveOutlineUseCustom"), true);
    setBool(rc, QStringLiteral("InactiveOutlineUseCustom"), true);
    setBool(rc, QStringLiteral("ActiveOutlineUsePalette"), false);
    setBool(rc, QStringLiteral("InactiveOutlineUsePalette"), false);
    setColor(rc, QStringLiteral("OutlineColor"), activeOutline);
    setColor(rc, QStringLiteral("InactiveOutlineColor"), inactiveOutline);
    setInt(rc, QStringLiteral("ActiveOutlineAlpha"), 255);
    setInt(rc, QStringLiteral("InactiveOutlineAlpha"), 255);
    setDouble(rc, QStringLiteral("OutlineThickness"), 1.0);
    setDouble(rc, QStringLiteral("InactiveOutlineThickness"), 1.0);

    setBool(rc, QStringLiteral("OutlineIsGradient"), false);
    setBool(rc, QStringLiteral("InactiveOutlineIsGradient"), false);
    setDouble(rc, QStringLiteral("SecondOutlineThickness"), 0.0);
    setDouble(rc, QStringLiteral("InactiveSecondOutlineThickness"), 0.0);
    setBool(rc, QStringLiteral("SecondOutlineIsGradient"), false);
    setBool(rc, QStringLiteral("InactiveSecondOutlineIsGradient"), false);
    setDouble(rc, QStringLiteral("OuterOutlineThickness"), 0.0);
    setDouble(rc, QStringLiteral("InactiveOuterOutlineThickness"), 0.0);
    setBool(rc, QStringLiteral("OuterOutlineIsGradient"), false);
    setBool(rc, QStringLiteral("InactiveOuterOutlineIsGradient"), false);

    if (changed)
        syncConfig(config);
    return changed;
}

bool WindowRoundingBridge::setPluginEnabled(bool enabled) {
    auto config = KSharedConfig::openConfig(QStringLiteral("kwinrc"), KConfig::NoGlobals);
    config->reparseConfiguration();
    KConfigGroup plugins = config->group(QStringLiteral("Plugins"));
    if (plugins.readEntry(QStringLiteral("kwin4_effect_shapecornersEnabled"), !enabled) == enabled)
        return false;
    plugins.writeEntry(QStringLiteral("kwin4_effect_shapecornersEnabled"), enabled);
    syncConfig(config);
    return true;
}

bool WindowRoundingBridge::writeDarklyRoundedCorners(bool rounded) {
    auto config = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
    config->reparseConfiguration();
    KConfigGroup windeco = config->group(QStringLiteral("Windeco"));
    if (windeco.readEntry(QStringLiteral("RoundedCorners"), !rounded) == rounded)
        return false;
    windeco.writeEntry(QStringLiteral("RoundedCorners"), rounded);
    syncConfig(config);
    return true;
}

void WindowRoundingBridge::saveDarklyOriginal(bool original) {
    const QString path = darklyStatePath();
    if (QFileInfo::exists(path))
        return;
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile file(path);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return;
    file.write(original ? "true\n" : "false\n");
}

bool WindowRoundingBridge::restoreDarklyRoundedCorners() {
    const QString path = darklyStatePath();
    QFile file(path);
    if (!file.exists())
        return true;
    if (!file.open(QIODevice::ReadOnly))
        return false;
    const QString original = QString::fromUtf8(file.readAll()).trimmed();
    file.close();
    writeDarklyRoundedCorners(original != QStringLiteral("false"));
    QFile::remove(path);
    return true;
}

bool WindowRoundingBridge::callEffectMethod(const QString& method, bool* result) const {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return false;
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"),
        QStringLiteral("/Effects"), QStringLiteral("org.kde.kwin.Effects"), method);
    message << QLatin1String(kEffectName);
    const QDBusMessage reply = bus.call(message, QDBus::Block, 2000);
    if (reply.type() == QDBusMessage::ErrorMessage)
        return false;
    if (result)
        *result = reply.arguments().isEmpty() ? true : reply.arguments().constFirst().toBool();
    return true;
}

bool WindowRoundingBridge::kwinEffectLoaded() const {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return false;
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"),
        QStringLiteral("/Effects"), QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("isEffectLoaded"));
    message << QLatin1String(kEffectName);
    const QDBusMessage reply = bus.call(message, QDBus::Block, 1000);
    return reply.type() != QDBusMessage::ErrorMessage && !reply.arguments().isEmpty() &&
        reply.arguments().constFirst().toBool();
}

void WindowRoundingBridge::reconfigureKwin() const {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    bus.send(QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/KWin"),
        QStringLiteral("org.kde.KWin"), QStringLiteral("reconfigure")));
}

void WindowRoundingBridge::reconfigureEffect() const {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"),
        QStringLiteral("/Effects"), QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("reconfigureEffect"));
    message << QLatin1String(kEffectName);
    bus.send(message);
}

bool WindowRoundingBridge::apply(
    bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline) {
    refresh();

    const bool usable = enabled && m_available;
    const bool configChanged = writeConfig(usable, radius, activeOutline, inactiveOutline);

    if (!usable) {
        QDBusConnection bus = QDBusConnection::sessionBus();
        if (bus.isConnected())
            callEffectMethod(QStringLiteral("unloadEffect"));
        setLoaded(false);
        restoreDarklyRoundedCorners();
        if (configChanged)
            reconfigureKwin();
        return !enabled;
    }

    if (!m_loaded) {
        bool loaded = false;
        const bool supported = callEffectMethod(QStringLiteral("loadEffect"), &loaded);
        if (!supported || !loaded)
            loaded = kwinEffectLoaded();
        if (!loaded) {
            setPluginEnabled(false);
            setLoaded(false);
            restoreDarklyRoundedCorners();
            reconfigureKwin();
            return false;
        }
        setLoaded(true);
        reconfigureKwin();
    } else if (configChanged) {
        reconfigureEffect();
    }

    if (!QFileInfo::exists(darklyStatePath())) {
        auto darkly = KSharedConfig::openConfig(QStringLiteral("darklyrc"), KConfig::NoGlobals);
        darkly->reparseConfiguration();
        const bool original = darkly->group(QStringLiteral("Windeco"))
                                  .readEntry(QStringLiteral("RoundedCorners"), true);
        saveDarklyOriginal(original);
    }
    writeDarklyRoundedCorners(false);
    return true;
}

} // namespace caelestia::services
