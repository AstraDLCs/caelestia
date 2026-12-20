#include "tickingservice.hpp"

#include "../Config/dashboardconfig.hpp"
#include "../Config/rootnodes.hpp"

namespace caelestia::services {

ResourceTicker::ResourceTicker(QObject* parent)
    : QObject(parent) {
    const auto* dash = caelestia::config::ConfigSingleton::instance()->dashboard();
    if (dash) {
        if (dash->resourceUpdateInterval() > 0) {
            m_interval = dash->resourceUpdateInterval();
        }
        QObject::connect(dash, &caelestia::config::DashboardConfig::resourceUpdateIntervalChanged, this, [this, dash] {
            const int ms = dash->resourceUpdateInterval();
            if (ms <= 0 || ms == m_interval) {
                return;
            }
            m_interval = ms;
            if (m_timer.isActive() && m_timer.interval() != 0) {
                m_timer.start(ms);
            }
            Q_EMIT intervalChanged();
        });
    }
    QObject::connect(&m_timer, &QTimer::timeout, this, &ResourceTicker::tick);
}

ResourceTicker* ResourceTicker::instance() {
    static auto* s_instance = new ResourceTicker();
    return s_instance;
}

ResourceTicker* ResourceTicker::create(QQmlEngine* engine, QJSEngine* jsEngine) {
    Q_UNUSED(engine);
    Q_UNUSED(jsEngine);
    QQmlEngine::setObjectOwnership(instance(), QQmlEngine::CppOwnership);
    return instance();
}

int ResourceTicker::interval() const {
    return m_interval;
}

void ResourceTicker::attach(TickingService* service) {
    if (!service || m_services.contains(service)) {
        return;
    }
    m_services.append(service);
    // Defer the sample until after the subscriber finishes construction. Restarting
    // an active timer keeps every subscriber on the same phase.
    if (!m_timer.isActive() || m_timer.interval() != 0) {
        m_timer.start(0);
    }
}

void ResourceTicker::detach(TickingService* service) {
    m_services.removeAll(service);
    if (m_services.isEmpty()) {
        m_timer.stop();
    }
}

void ResourceTicker::tick() {
    if (m_timer.interval() == 0) {
        m_timer.start(m_interval);
    }

    const QList<TickingService*> services = m_services;
    for (TickingService* service : services) {
        if (m_services.contains(service)) {
            service->tick();
        }
    }

    Q_EMIT ticked();
}

TickingService::TickingService(QObject* parent)
    : Service(parent) {
    QObject::connect(
        ResourceTicker::instance(), &ResourceTicker::intervalChanged, this, &TickingService::updateIntervalChanged);
}

TickingService::~TickingService() {
    ResourceTicker::instance()->detach(this);
}

int TickingService::updateInterval() const {
    return ResourceTicker::instance()->interval();
}

void TickingService::start() {
    ResourceTicker::instance()->attach(this);
}

void TickingService::stop() {
    ResourceTicker::instance()->detach(this);
    onStopped();
}

} // namespace caelestia::services
