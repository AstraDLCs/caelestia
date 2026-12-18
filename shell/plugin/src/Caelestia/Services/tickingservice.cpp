#include "tickingservice.hpp"

#include "../Config/dashboardconfig.hpp"
#include "../Config/rootnodes.hpp"

namespace caelestia::services {

TickingService::TickingService(QObject* parent)
    : Service(parent) {
    QObject::connect(&m_pollTimer, &QTimer::timeout, this, [this] {
        if (m_pollTimer.interval() == 0) {
            m_pollTimer.start(m_interval);
        }
        tick();
    });

    const auto* dash = caelestia::config::ConfigSingleton::instance()->dashboard();
    applyInterval(dash->resourceUpdateInterval());
    QObject::connect(dash, &caelestia::config::DashboardConfig::resourceUpdateIntervalChanged, this, [this, dash] {
        applyInterval(dash->resourceUpdateInterval());
    });
}

int TickingService::updateInterval() const {
    return m_interval;
}

void TickingService::start() {
    // Defer the first sample until after the subscriber finishes construction.
    // The same timer cancels both the pending sample and periodic updates.
    m_pollTimer.start(0);
}

void TickingService::stop() {
    m_pollTimer.stop();
    onStopped();
}

void TickingService::applyInterval(int ms) {
    if (ms <= 0 || ms == m_interval) {
        return;
    }
    m_interval = ms;
    if (m_pollTimer.isActive() && m_pollTimer.interval() != 0) {
        m_pollTimer.start(ms);
    }
    Q_EMIT updateIntervalChanged();
}

} // namespace caelestia::services
