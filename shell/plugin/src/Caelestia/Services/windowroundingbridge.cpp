#include "windowroundingbridge.hpp"

#include <qdbusconnection.h>
#include <qdbusmessage.h>
#include <qdbuspendingcall.h>
#include <qdbuspendingreply.h>
#include <qdebug.h>
#include <qtimer.h>

#include <algorithm>

#include "windowroundingconfig.hpp"

namespace caelestia::services {

namespace {

constexpr auto kEffectName = "kwin4_effect_shapecorners";
constexpr int kAvailabilityPollMs = 3000;
constexpr int kDBusTimeoutMs = 1000;

void unloadEffect() {
    const QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("unloadEffect"));
    message << QLatin1String(kEffectName);
    bus.send(message);
}

void reconfigureKwin() {
    const QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    bus.send(QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/KWin"),
        QStringLiteral("org.kde.KWin"), QStringLiteral("reconfigure")));
}

void reconfigureEffect() {
    const QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("reconfigureEffect"));
    message << QLatin1String(kEffectName);
    bus.send(message);
}

void applyDarklyRounding(bool disable) {
    const bool ok =
        disable ? WindowRoundingConfig::disableDarklyRounding() : WindowRoundingConfig::restoreDarklyRoundedCorners();
    if (!ok)
        qWarning("WindowRoundingBridge: could not update Darkly corner state");
}

} // namespace

WindowRoundingBridge::WindowRoundingBridge(QObject* parent)
    : QObject(parent)
    , m_available(WindowRoundingConfig::pluginInstalled()) {
    m_availabilityTimer = new QTimer(this);
    m_availabilityTimer->setInterval(kAvailabilityPollMs);
    connect(m_availabilityTimer, &QTimer::timeout, this, &WindowRoundingBridge::refreshAvailability);
    m_availabilityTimer->start();
}

void WindowRoundingBridge::refresh() {
    refreshAvailability();
}

void WindowRoundingBridge::refreshAvailability() {
    const bool nowAvailable = WindowRoundingConfig::pluginInstalled();
    if (nowAvailable == m_available)
        return;
    m_available = nowAvailable;
    emit availabilityChanged();
}

void WindowRoundingBridge::setLoaded(bool loaded) {
    if (m_loaded == loaded)
        return;
    m_loaded = loaded;
    emit loadedChanged();
}

void WindowRoundingBridge::setFailed(bool failed) {
    if (m_failed == failed)
        return;
    m_failed = failed;
    emit failedChanged();
}

void WindowRoundingBridge::failEnable() {
    m_loading = false;
    WindowRoundingConfig::setPluginEnabled(false);
    setLoaded(false);
    setFailed(true);
    applyDarklyRounding(false);
    reconfigureKwin();
}

void WindowRoundingBridge::requestEnable(quint64 generation) {
    setFailed(false);
    const QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        failEnable();
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("isEffectLoaded"));
    message << QLatin1String(kEffectName);
    const auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(message, kDBusTimeoutMs), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, generation](QDBusPendingCallWatcher* finished) {
        finished->deleteLater();
        const QDBusPendingReply<bool> reply = *finished;
        if (generation != m_generation) {
            if (!m_applied.enabled)
                unloadEffect();
            return;
        }
        if (!reply.isError() && reply.value()) {
            m_loading = false;
            setLoaded(true);
            applyDarklyRounding(true);
            return;
        }
        loadEffect(generation);
    });
    // NOLINTNEXTLINE(clang-analyzer-cplusplus.NewDeleteLeaks): the watcher is parented to this object.
}

void WindowRoundingBridge::loadEffect(quint64 generation) {
    const QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        failEnable();
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("loadEffect"));
    message << QLatin1String(kEffectName);
    const auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(message, kDBusTimeoutMs), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, generation](QDBusPendingCallWatcher* finished) {
        finished->deleteLater();
        if (generation != m_generation) {
            if (!m_applied.enabled)
                unloadEffect();
            return;
        }
        const QDBusPendingReply<bool> reply = *finished;
        m_loading = false;
        if (reply.isError() || !reply.value()) {
            failEnable();
            return;
        }
        setLoaded(true);
        applyDarklyRounding(true);
        reconfigureKwin();
    });
}

bool WindowRoundingBridge::apply(
    bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline, const QVariantMap& options) {
    refreshAvailability();

    const bool usable = enabled && m_available;
    const int clamped = std::clamp(radius, 0, WindowRoundingConfig::kMaxRadius);
    const QColor normalizedActive = WindowRoundingConfig::normalizedOutline(activeOutline);
    const QColor normalizedInactive = WindowRoundingConfig::normalizedOutline(inactiveOutline);
    const WindowRoundingOptions parsedOptions = WindowRoundingConfig::parseOptions(options);

    if (m_hasApplied && m_applied.enabled == usable && m_applied.radius == clamped &&
        m_applied.activeOutline == normalizedActive && m_applied.inactiveOutline == normalizedInactive &&
        m_applied.options == parsedOptions) {
        if (!usable)
            return true;
        if (m_loaded) {
            applyDarklyRounding(true);
            return true;
        }
        if (!m_loading)
            requestEnable(m_generation);
        return true;
    }

    m_hasApplied = true;
    m_applied = {
        .enabled = usable,
        .radius = clamped,
        .activeOutline = normalizedActive,
        .inactiveOutline = normalizedInactive,
        .options = parsedOptions,
    };
    const bool configChanged =
        WindowRoundingConfig::writeEffectConfig(usable, clamped, normalizedActive, normalizedInactive, parsedOptions);
    const quint64 generation = ++m_generation;

    if (!usable) {
        m_loading = false;
        setFailed(false);
        unloadEffect();
        setLoaded(false);
        applyDarklyRounding(false);
        if (configChanged)
            reconfigureKwin();
        return !enabled;
    }

    setFailed(false);
    if (m_loaded) {
        if (configChanged)
            reconfigureEffect();
        applyDarklyRounding(true);
        return true;
    }

    const QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        failEnable();
        return false;
    }
    m_loading = true;
    requestEnable(generation);
    return true;
}

} // namespace caelestia::services
