#include "windowroundingbridge.hpp"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QTimer>
#include <QtGlobal>

#include "windowroundingconfig.hpp"

namespace caelestia::services {

namespace {

constexpr auto kEffectName = "kwin4_effect_shapecorners";
constexpr int kAvailabilityPollMs = 3000;
constexpr int kDBusTimeoutMs = 1000;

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

void WindowRoundingBridge::unloadEffect() const {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("unloadEffect"));
    message << QLatin1String(kEffectName);
    bus.send(message);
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
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("reconfigureEffect"));
    message << QLatin1String(kEffectName);
    bus.send(message);
}

void WindowRoundingBridge::failEnable() {
    m_loading = false;
    WindowRoundingConfig::setPluginEnabled(false);
    setLoaded(false);
    setFailed(true);
    WindowRoundingConfig::restoreDarklyRoundedCorners();
    reconfigureKwin();
}

void WindowRoundingBridge::requestEnable(quint64 generation) {
    setFailed(false);
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        failEnable();
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("isEffectLoaded"));
    message << QLatin1String(kEffectName);
    auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(message, kDBusTimeoutMs), this);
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
            if (!WindowRoundingConfig::disableDarklyRounding())
                qWarning("WindowRoundingBridge: could not save Darkly corner state");
            return;
        }
        loadEffect(generation);
    });
}

void WindowRoundingBridge::loadEffect(quint64 generation) {
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        failEnable();
        return;
    }
    QDBusMessage message = QDBusMessage::createMethodCall(QStringLiteral("org.kde.KWin"), QStringLiteral("/Effects"),
        QStringLiteral("org.kde.kwin.Effects"), QStringLiteral("loadEffect"));
    message << QLatin1String(kEffectName);
    auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(message, kDBusTimeoutMs), this);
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
        if (!WindowRoundingConfig::disableDarklyRounding())
            qWarning("WindowRoundingBridge: could not save Darkly corner state");
        reconfigureKwin();
    });
}

bool WindowRoundingBridge::apply(bool enabled, int radius, const QColor& activeOutline, const QColor& inactiveOutline) {
    refreshAvailability();

    const bool usable = enabled && m_available;
    const int clamped = qBound(0, radius, WindowRoundingConfig::kMaxRadius);
    const QColor normalizedActive = WindowRoundingConfig::normalizedOutline(activeOutline);
    const QColor normalizedInactive = WindowRoundingConfig::normalizedOutline(inactiveOutline);

    if (m_hasApplied && m_applied.enabled == usable && m_applied.radius == clamped &&
        m_applied.activeOutline == normalizedActive && m_applied.inactiveOutline == normalizedInactive) {
        if (!usable)
            return true;
        if (m_loaded) {
            WindowRoundingConfig::disableDarklyRounding();
            return true;
        }
        if (!m_loading)
            requestEnable(m_generation);
        return true;
    }

    m_hasApplied = true;
    m_applied = {
        .enabled = usable, .radius = clamped, .activeOutline = normalizedActive, .inactiveOutline = normalizedInactive
    };
    const bool configChanged =
        WindowRoundingConfig::writeEffectConfig(usable, clamped, normalizedActive, normalizedInactive);
    const quint64 generation = ++m_generation;

    if (!usable) {
        m_loading = false;
        setFailed(false);
        unloadEffect();
        setLoaded(false);
        WindowRoundingConfig::restoreDarklyRoundedCorners();
        if (configChanged)
            reconfigureKwin();
        return !enabled;
    }

    setFailed(false);
    if (m_loaded) {
        if (configChanged)
            reconfigureEffect();
        if (!WindowRoundingConfig::disableDarklyRounding())
            qWarning("WindowRoundingBridge: could not save Darkly corner state");
        return true;
    }

    if (!QDBusConnection::sessionBus().isConnected()) {
        failEnable();
        return false;
    }
    m_loading = true;
    requestEnable(generation);
    return true;
}

} // namespace caelestia::services
